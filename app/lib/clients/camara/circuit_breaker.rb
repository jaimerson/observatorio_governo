module Camara
  # Shared "stop hammering a sick API" switch (a circuit breaker), backed by Redis so
  # every process and host agrees, like Throttle.
  #
  #   closed     normal operation.
  #   open       after a failure (HTTP 429, 5xx, timeout, connection error) no request is
  #              made until the cooldown ends: base_delay, then twice that after each
  #              further failed attempt, capped at max_delay. A 429's Retry-After is
  #              honoured if it asks for longer.
  #   half-open  once the cooldown ends, exactly ONE caller is let through as a probe
  #              (the rest keep waiting, so recovery doesn't become a stampede).
  #              If it succeeds the circuit closes and everything resumes; if it fails
  #              the circuit reopens with a longer cooldown.
  #
  # Sentry is told only about persistent trouble: when `alert_after` consecutive
  # attempts have failed (one alert per outage, re-armed when the API recovers).
  # A one-off failure that the next attempt cures never reaches Sentry.
  #
  # All state changes are single Lua scripts (atomic) on Redis's own clock.
  class CircuitBreaker
    ALLOW = <<~LUA.freeze
      local t = redis.call('TIME')
      local now = t[1] * 1000 + math.floor(t[2] / 1000)
      local open_until = tonumber(redis.call('HGET', KEYS[1], 'open_until'))
      if open_until == nil then return 0 end
      if now < open_until then return open_until - now end

      -- Cooldown over: let one probe through at a time.
      local probe_until = tonumber(redis.call('HGET', KEYS[1], 'probe_until')) or 0
      if now < probe_until then return math.min(probe_until - now, tonumber(ARGV[2])) end
      redis.call('HSET', KEYS[1], 'probe_until', now + tonumber(ARGV[1]))
      return 0
    LUA

    # ARGV: base_ms, max_ms, retry_after_ms, alert_after, reason, alert_now (0/1), memory_ms
    # Returns { failures, cooldown_ms, alert (0/1), outage_ms }.
    FAILURE = <<~LUA.freeze
      local key = KEYS[1]
      local t = redis.call('TIME')
      local now = t[1] * 1000 + math.floor(t[2] / 1000)
      local open_until = tonumber(redis.call('HGET', key, 'open_until'))
      local failures = tonumber(redis.call('HGET', key, 'failures')) or 0

      -- Still cooling down: this is a straggler that was already in flight when the
      -- circuit opened. It says nothing new, so don't escalate the backoff for it.
      if open_until ~= nil and now < open_until then return { failures, 0, 0, 0 } end

      failures = failures + 1
      local base = tonumber(ARGV[1])
      local max = tonumber(ARGV[2])
      local backoff = math.min(base * 2 ^ math.min(failures - 1, 20), max)
      local cooldown = math.max(backoff, math.min(tonumber(ARGV[3]), max))

      redis.call('HSET', key, 'failures', failures, 'open_until', now + cooldown, 'probe_until', 0, 'last_reason', ARGV[5])
      if failures == 1 then redis.call('HSET', key, 'since', now) end

      local alert = 0
      if (failures >= tonumber(ARGV[4]) or ARGV[6] == '1') and redis.call('HGET', key, 'alerted') ~= '1' then
        redis.call('HSET', key, 'alerted', 1)
        alert = 1
      end

      -- State forgets itself if nobody tries again for a long while.
      redis.call('PEXPIRE', key, math.max(cooldown + max, tonumber(ARGV[7])))
      local since = tonumber(redis.call('HGET', key, 'since')) or now
      return { failures, cooldown, alert, now - since }
    LUA

    # Returns { recovered (0/1), failures, alerted (0/1), outage_ms }.
    SUCCESS = <<~LUA.freeze
      local key = KEYS[1]
      local t = redis.call('TIME')
      local now = t[1] * 1000 + math.floor(t[2] / 1000)
      local open_until = tonumber(redis.call('HGET', key, 'open_until'))

      -- A success that was already in flight when the circuit opened proves nothing.
      if open_until ~= nil and now < open_until then return { 0, 0, 0, 0 } end
      if redis.call('EXISTS', key) == 0 then return { 0, 0, 0, 0 } end

      local failures = tonumber(redis.call('HGET', key, 'failures')) or 0
      local alerted = 0
      if redis.call('HGET', key, 'alerted') == '1' then alerted = 1 end
      local since = tonumber(redis.call('HGET', key, 'since')) or now
      redis.call('DEL', key)
      return { 1, failures, alerted, now - since }
    LUA

    PROBE_TTL_MS = 60_000      # a probe that never reports back is forgotten after this
    PROBE_RETRY_MS = 5_000     # how long callers wait while someone else is probing

    DEFAULT_NOTIFIER = lambda do |info|
      IssueReporter.error(
        "Câmara API unavailable: #{info[:failures]} consecutive failures " \
        "over #{info[:outage_seconds]}s (#{info[:reason]})",
        fingerprint: "camara-api-unavailable", **info
      )
    end

    # base_delay / max_delay: seconds. memory: at least how long (seconds) an open circuit is remembered.
    # alert_after: consecutive failed attempts that
    # count as persistent. notifier: called with a Hash (no personal data) once per outage.
    # label: what the log lines call the thing being protected (News::Client reuses this class per outlet).
    def initialize(base_delay: 30, max_delay: 900, alert_after: 5, key: "camara:breaker",
                   redis: Throttle.default_redis, notifier: DEFAULT_NOTIFIER, label: "Camara API", memory: 0)
      @memory_ms = (memory * 1000).to_i
      @base_ms = (base_delay * 1000).to_i
      @max_ms = (max_delay * 1000).to_i
      @alert_after = alert_after
      @key = key
      @redis = redis
      @notifier = notifier
      @label = label
    end

    # Call before each API request. Returns if it may go ahead; otherwise raises
    # CircuitOpen with how long to wait. Fails closed if Redis is unreachable
    # (like Throttle: protecting their servers matters more than our latency).
    def allow!
      wait_ms = @redis.eval(ALLOW, keys: [ @key ], argv: [ PROBE_TTL_MS, PROBE_RETRY_MS ])
      raise open_error(wait_ms / 1000.0) if wait_ms.positive?
    rescue Redis::BaseError => e
      raise unavailable_error("Circuit breaker unavailable (#{e.class}): #{e.message}")
    end

    # The API answered properly: close the circuit if it was recovering.
    def success
      recovered, failures, _alerted, outage_ms = @redis.eval(SUCCESS, keys: [ @key ])
      return unless recovered == 1

      Rails.logger.info("#{@label} recovered after #{failures} failed attempts over #{(outage_ms / 1000.0).round}s")
    rescue Redis::BaseError => e
      log_unavailable(e)
    end

    # The API failed (429, 5xx, timeout...): open the circuit. `reason` is a short,
    # non-identifying label ("HTTP 503"); retry_after (seconds) comes from a 429; alert_now reports at once
    # (still once per outage), for failures that will not cure themselves.
    # Returns the cooldown in seconds (0 for a straggler that changed nothing).
    def failure(reason:, retry_after: nil, alert_now: false)
      failures, cooldown_ms, alert, outage_ms = @redis.eval(
        FAILURE, keys: [ @key ],
                 argv: [ @base_ms, @max_ms, ((retry_after || 0) * 1000).to_i, @alert_after, reason.to_s.first(100),
                         alert_now ? 1 : 0, @memory_ms ]
      )
      cooldown = cooldown_ms / 1000.0
      if cooldown_ms.positive?
        Rails.logger.warn("#{@label} failure ##{failures} (#{reason}); pausing requests for #{cooldown.round(1)}s")
      end
      if alert == 1
        notify(failures: failures, outage_seconds: (outage_ms / 1000.0).round, reason: reason.to_s,
               cooldown_seconds: cooldown)
      end
      cooldown
    rescue Redis::BaseError => e
      log_unavailable(e)
      0
    end

    private

    # What subclasses (Claude::CircuitBreaker) change.
    def open_error(seconds) = CircuitOpen.new(seconds)
    def unavailable_error(message) = Camara::Error.new(message)

    def notify(info)
      @notifier.call(info)
    rescue StandardError => e
      IssueReporter.error("Camara circuit breaker: notifier failed (#{e.class}: #{e.message})",
                          fingerprint: "camara-breaker-notifier")
    end

    def log_unavailable(error)
      IssueReporter.error("Camara circuit breaker: Redis unavailable (#{error.class}: #{error.message})",
                          fingerprint: "camara-breaker-redis")
    end
  end
end
