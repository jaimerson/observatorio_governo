module Camara
  # Raised instead of sleeping when we have no request budget left. Never block a
  # thread on the rate limit: the caller (a job) re-schedules itself after
  # #retry_after seconds.
  class Throttled < StandardError
    attr_reader :retry_after

    def initialize(retry_after)
      @retry_after = retry_after
      super("Câmara API throttled; retry in #{retry_after.round(2)}s")
    end
  end
end
