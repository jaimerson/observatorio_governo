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

    # Like SCRIPT, but a caller who has to wait still gets a slot: the TAT moves on and the caller is
    # told when its turn is. Callers queue up in order, each waiting exactly its turn, instead of
    # all coming back to compete every few milliseconds. Refuses (reserving nothing) when the
    # turn would be more than ARGV[3] ms away, so the line can't grow without bound.
    RESERVE_SCRIPT = <<~LUA.freeze
      local t = redis.call('TIME')
      local now = t[1] * 1000 + math.floor(t[2] / 1000)
      local interval = tonumber(ARGV[1])
      local burst = tonumber(ARGV[2])
      local horizon = tonumber(ARGV[3])

      local tat = tonumber(redis.call('GET', KEYS[1]))
      if tat == nil or tat < now then tat = now end

      local wait = tat - (burst - 1) * interval - now
      if wait < 0 then wait = 0 end
      if wait > horizon then
        return { wait, 0 }
      end

      redis.call('SET', KEYS[1], tat + interval, 'PX', tat + interval - now + 1000)
      return { wait, 1 }
    LUA

    # How far ahead of now a slot may be reserved (the longest anyone is told to wait in line).
    MAX_QUEUE_SECONDS = 120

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
      raise unavailable(e)
    end

    # Takes a place in line. Returns [seconds, reserved]: wait that long (0 = go now) and then the
    # request is yours, no need to ask again. reserved is false only when the line is too long
    # (more than MAX_QUEUE_SECONDS), in which case nothing is reserved and `seconds` is how long the
    # line is; come back later.
    def reserve(max_wait: MAX_QUEUE_SECONDS)
      wait_ms, reserved = @redis.eval(RESERVE_SCRIPT, keys: [ @key ],
                                                      argv: [ @interval_ms, @burst, (max_wait * 1000).to_i ])
      [ wait_ms / 1000.0, reserved == 1 ]
    rescue Redis::BaseError => e
      raise unavailable(e)
    end

    private

    # Fail closed: without the shared counter we can't know our budget, and protecting their
    # servers matters more than our latency. Retried with backoff.
    def unavailable(error) = Camara::Error.new("Throttle unavailable (#{error.class}): #{error.message}")
  end
end
