module Camara
  # Distributed rate limiter shared by every process/thread/host that talks to
  # the Câmara API, backed by Redis.
  #
  # Algorithm: GCRA (generic cell rate algorithm, a.k.a. "leaky bucket as a
  # meter"). Redis stores a single number, the "theoretical arrival time" (TAT)
  # of the next request. Each request may go through if now >= TAT - (burst-1)*interval;
  # it then pushes TAT forward by one interval. Compared with a fixed-window
  # counter or a "sleep and retry" loop it
  #   * has no window-boundary bursts (2x the limit around the edge of a window),
  #   * is atomic (one Lua script, so no check-then-set race between workers),
  #   * uses Redis's own clock (TIME), so skewed host clocks don't matter,
  #   * stores one key with a TTL, and
  #   * tells the caller exactly how long to wait, so nobody has to poll or sleep.
  class Throttle
    SCRIPT = <<~LUA.freeze
      local t = redis.call('TIME')
      local now = t[1] * 1000 + math.floor(t[2] / 1000)
      local interval = tonumber(ARGV[1])
      local burst = tonumber(ARGV[2])

      local tat = tonumber(redis.call('GET', KEYS[1]))
      if tat == nil or tat < now then tat = now end

      local allow_at = tat - (burst - 1) * interval
      if now < allow_at then
        return allow_at - now
      end

      redis.call('SET', KEYS[1], tat + interval, 'PX', tat + interval - now + 1000)
      return 0
    LUA

    # rate:  sustained requests per second, across the whole fleet
    # burst: how many requests may be made back-to-back after a quiet period
    def initialize(rate: 2.0, burst: 2, key: "camara:throttle", redis: self.class.default_redis)
      @interval_ms = (1000.0 / rate).ceil
      @burst = burst
      @key = key
      @redis = redis
    end

    # Seconds between requests at the sustained rate.
    def interval = @interval_ms / 1000.0

    def self.default_redis
      @default_redis ||= Redis.new(url: ENV.fetch("REDIS_URL", "redis://localhost:6379/0"))
    end

    # Reserves one request slot. Returns 0 if the caller may proceed now, or the
    # number of seconds to wait before trying again (nothing is reserved then).
    def acquire
      wait_ms = @redis.eval(SCRIPT, keys: [ @key ], argv: [ @interval_ms, @burst ])
      wait_ms / 1000.0
    rescue Redis::BaseError => e
      # Fail closed: without the shared counter we can't know our budget, and
      # protecting their servers matters more than our latency. Retried with backoff.
      raise Camara::Error, "Throttle unavailable (#{e.class}): #{e.message}"
    end
  end
end
