# Daily: begins the pass that refreshes the AI summaries of the active deputies (Deputy.active), one deputy (and at
# most one API call) per job.
class StartAiSummariesJob < ApplicationJob
  queue_as :default

  def perform
    return unless Claude::Client.configured?

    first = Deputy.active.order(:id).pick(:id)
    GenerateAiSummaryJob.perform_later(first, AiSummaryRun.start) if first
  end
end
