# One deputy's summary, then the next deputy's job: a single request is in flight at a time. While the API is
# unavailable the same job keeps coming back when the circuit breaker allows it.
class GenerateAiSummaryJob < ApplicationJob
  queue_as :default

  rescue_from(Claude::CircuitOpen) { |e| retry_job(wait: e.retry_after + rand * 5) }

  # A deputy that keeps failing does not stall the rest.
  retry_on Claude::Error, wait: :polynomially_longer, attempts: 5 do |job, error|
    IssueReporter.warn("AI summary given up for now: #{error.message}", fingerprint: "ai-summary-failed")
    job.enqueue_next
  end

  def perform(deputy_id)
    return unless Claude::Client.configured?

    deputy = Deputy.find_by(id: deputy_id)
    generate(deputy) if deputy
    enqueue_next
  end

  def enqueue_next
    following = Deputy.where("id > ?", arguments.first).order(:id).pick(:id)
    self.class.perform_later(following) if following
  end

  private

  def generate(deputy)
    AiSummaryGenerator.call(deputy)
  rescue Claude::Rejected => e
    IssueReporter.warn(e.message, fingerprint: "ai-summary-rejected", deputy_id: deputy.id)
  end
end
