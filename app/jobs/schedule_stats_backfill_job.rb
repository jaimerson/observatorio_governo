# Walks every deputy's history back, a batch at a time (see StatsChain). Every run queues the
# next batch of the deputies furthest behind (the ones asked for longest ago), a few seconds apart so
# they don't all hit the API at once. Deputies whose history is complete are left alone, as are ones
# queued so recently that their batch may still be running. It makes no API call itself.
# STATS_BACKFILL_DEPUTIES sets how many deputies per run (default 50).
class ScheduleStatsBackfillJob < ApplicationJob
  queue_as :default

  SPACING = 5.seconds
  CLAIM_FOR = 30.minutes

  def perform
    self.class.queue_deputies(limit: ENV.fetch("STATS_BACKFILL_DEPUTIES", 50).to_i)
  end

  # Queues the next batch of up to `limit` deputies still needing their history (nil = all), `spacing` apart.
  def self.queue_deputies(limit: nil, spacing: SPACING)
    scope = Deputy.where(backfill_completed_at: nil)
                  .where("backfill_requested_at IS NULL OR backfill_requested_at < ?", CLAIM_FOR.ago)
                  .order(Deputy.in_office_first, Arel.sql("backfill_requested_at ASC NULLS FIRST"), :id)
    deputies = (limit ? scope.limit(limit) : scope).to_a
    Deputy.where(id: deputies).update_all(backfill_requested_at: Time.current)
    deputies.each_with_index { |deputy, i|
 FetchDeputyBackfillJob.set(wait: (i * spacing).seconds).perform_later(deputy.external_id) }
    deputies.size
  end
end
