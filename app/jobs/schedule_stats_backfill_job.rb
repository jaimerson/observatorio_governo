# Trickles the statistics history in, a deputy at a time. Every run (see the schedule) queues a few
# deputies' FetchDeputyBackfillJob, a minute apart, so the long past of all 500+ deputies never
# competes with the rest of the app for the API's budget. Deputies whose history is done are
# left alone; ones queued recently (and maybe still running) are skipped. It makes no API call.
# STATS_BACKFILL_DEPUTIES sets how many deputies per run (default 10, a minute apart).
class ScheduleStatsBackfillJob < ApplicationJob
  queue_as :default

  SPACING = 1.minute
  CLAIM_FOR = 3.hours

  def perform
    self.class.queue_deputies(limit: ENV.fetch("STATS_BACKFILL_DEPUTIES", 10).to_i)
  end

  # Queues the next `limit` deputies still needing their history (nil = all of them), `spacing` apart.
  def self.queue_deputies(limit: nil, spacing: SPACING)
    scope = Deputy.where.not(history_fetched_at: nil).where(backfill_completed_at: nil)
                  .where("backfill_requested_at IS NULL OR backfill_requested_at < ?", CLAIM_FOR.ago).order(:id)
    deputies = (limit ? scope.limit(limit) : scope).to_a
    Deputy.where(id: deputies).update_all(backfill_requested_at: Time.current)
    deputies.each_with_index { |deputy, i| FetchDeputyBackfillJob.set(wait: (i * spacing).seconds).perform_later(deputy.external_id) }
    deputies.size
  end
end
