module Camara
  # Raised, without calling the API, while the circuit breaker is open: the API has
  # been failing and we are waiting out an exponential backoff. Like Throttled, the
  # caller (a job) re-schedules itself after #retry_after seconds and this does not
  # use up its retry attempts. Deliberately not a Throttled: rake tasks (Patiently)
  # should fail fast rather than sleep through a cooldown that can last minutes.
  class CircuitOpen < StandardError
    attr_reader :retry_after

    def initialize(retry_after)
      @retry_after = retry_after
      super("Câmara API circuit open; retry in #{retry_after.round(1)}s")
    end
  end
end
