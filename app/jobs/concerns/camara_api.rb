# Include in any job that calls Camara::Client. Throttling and transient failures
# are handled here, so individual jobs only contain their own logic.
module CamaraApi
  extend ActiveSupport::Concern

  included do
    # Out of request budget: come back when the throttle says so. Uses rescue_from
    # (not retry_on) so waiting for the budget never consumes retry attempts. The
    # jitter keeps jobs that were throttled together from all waking up together.
    rescue_from(Camara::Throttled) { |e| retry_job(wait: e.retry_after + rand * 1.5) }

    retry_on Camara::Error, wait: :polynomially_longer, attempts: 6
  end

  private

  def camara
    @camara ||= Camara::Client.new
  end
end
