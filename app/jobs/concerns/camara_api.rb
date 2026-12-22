# Include in any job that calls Camara::Client. Throttling and transient failures
# are handled here, so individual jobs only contain their own logic.
module CamaraApi
  extend ActiveSupport::Concern

  included do
    # Out of request budget, or the API is down and the circuit breaker is waiting out its
    # backoff. When the throttle put us in line, come back exactly when our turn is due and go
    # straight through (the reservation travels with the job); otherwise come back when told to,
    # with jitter so jobs that were held back together don't all wake together. Uses rescue_from
    # (not retry_on) so waiting never consumes retry attempts.
    rescue_from(Camara::Throttled, Camara::CircuitOpen) do |e|
      reserved = e.respond_to?(:reserved?) && e.reserved?
      @reserved_slot = reserved ? Time.now.to_f + e.retry_after : nil
      retry_job(wait: e.retry_after + (reserved ? 0 : rand * 1.5))
    end

    retry_on Camara::Error, wait: :polynomially_longer, attempts: 6
  end

  def serialize = super.merge("reserved_slot" => @reserved_slot)

  def deserialize(job_data)
    super
    @reserved_slot = job_data["reserved_slot"]
  end

  private

  # A reservation is good for one request, and only around the time it was made for: a job that
  # was held up (Sidekiq stopped, a backlog) and comes back long after its turn must take a new
  # place in line, or all such jobs would go out at once. A later retry (say after a network
  # error) takes its place in line again.
  RESERVATION_GRACE = 2.0

  def camara
    due = @reserved_slot
    @reserved_slot = nil
    usable = due.is_a?(Numeric) && Time.now.to_f.between?(due - RESERVATION_GRACE, due + RESERVATION_GRACE)
    @camara ||= Camara::Client.new(reserved: usable ? true : false)
  end
end
