# Include in any job that calls Camara::Client. Throttling and transient failures
# are handled here, so individual jobs only contain their own logic.
module CamaraApi
  extend ActiveSupport::Concern

  included do
    # Out of request budget, or the API is down and the circuit breaker is waiting out
    # its backoff: come back when told to. Uses rescue_from (not retry_on) so waiting
    # never consumes retry attempts. The jitter keeps jobs that were held back together
    # from all waking up together.
    rescue_from(Camara::Throttled, Camara::CircuitOpen) { |e| retry_job(wait: e.retry_after + rand * 1.5) }

    retry_on Camara::Error, wait: :polynomially_longer, attempts: 6
  end

  private

  def camara
    @camara ||= Camara::Client.new
  end
end
