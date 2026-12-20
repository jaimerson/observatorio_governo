module Camara
  # Raised instead of sleeping when we have no request budget left. Never block a
  # thread on the rate limit: the caller (a job) re-schedules itself after
  # #retry_after seconds.
  class Throttled < StandardError
    attr_reader :retry_after

    # reserved: a slot at that time has been set aside for the caller (Throttle#reserve), so it
    # should come back exactly then and go straight through (see Client's `reserved:`).
    def initialize(retry_after, reserved: false)
      @retry_after = retry_after
      @reserved = reserved
      super("Câmara API throttled; retry in #{retry_after.round(2)}s")
    end

    def reserved? = @reserved
  end
end
