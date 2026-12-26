module Claude
  # Camara::CircuitBreaker's rules (see there), with its own state. A credential or billing failure is reported on
  # the first attempt, and the circuit is remembered for a week so that one outage stays one report even though
  # the summaries only run once a day.
  class CircuitBreaker < Camara::CircuitBreaker
    NOTIFIER = lambda do |info|
      IssueReporter.error("Claude API unavailable (#{info[:reason]}): AI summaries are paused",
                          fingerprint: "claude-api-unavailable", **info)
    end

    def initialize(key: "claude:breaker", notifier: NOTIFIER, **options)
      super(base_delay: 60, max_delay: 3600, key: key, notifier: notifier, label: "Claude API",
            memory: 7.days.to_i, **options)
    end

    private

    def open_error(seconds) = CircuitOpen.new(seconds)
    def unavailable_error(message) = Error.new(message)
  end
end
