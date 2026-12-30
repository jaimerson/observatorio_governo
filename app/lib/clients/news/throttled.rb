module News
  # Not now: the outlet's host is being left alone (our own throttle, its backoff after failures, or its HTTP 429).
  class Throttled < StandardError
    attr_reader :retry_after

    def initialize(retry_after)
      @retry_after = retry_after
      super("news host throttled; retry in #{retry_after.round(1)}s")
    end
  end
end
