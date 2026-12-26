module Claude
  # No request may be made for another `retry_after` seconds (see Claude::CircuitBreaker).
  class CircuitOpen < StandardError
    attr_reader :retry_after

    def initialize(retry_after)
      @retry_after = retry_after
      super("Claude circuit open for #{retry_after.round}s")
    end
  end
end
