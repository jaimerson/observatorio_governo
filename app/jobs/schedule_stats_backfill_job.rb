# Walks deputies' history back, a batch at a time (see StatsChain). Every run queues the next batch of the deputies
# furthest behind (the ones asked for longest ago), a few seconds apart so they don't all hit the API at once.
# Deputies whose history is complete are left alone, as are ones queued so recently that their batch may still be
# running. It makes no API call itself. Deputies in office come first; former deputies are collected once, and only
# when no deputy in office is left to do, fewer at a time (there are thousands).
# STATS_BACKFILL_DEPUTIES sets how many deputies in office per run (default 50), STATS_BACKFILL_FORMER how many
# former ones (default 30).
class ScheduleStatsBackfillJob < ApplicationJob
  queue_as :default

  SPACING = 5.seconds
  CLAIM_FOR = 30.minutes
  FORMER_CLAIM_FOR = 2.hours

  def perform
    self.class.queue_deputies(limit: ENV.fetch("STATS_BACKFILL_DEPUTIES", 50).to_i,
                              former_limit: ENV.fetch("STATS_BACKFILL_FORMER", 30).to_i)
  end

  # Queues the next batch of up to `limit` deputies still needing their history (nil = all), `spacing` apart.
  def self.queue_deputies(limit: nil, former_limit: limit, spacing: SPACING)
    deputies = claimable(Deputy.in_office, CLAIM_FOR, limit)
    deputies = claimable(Deputy.not_in_office, FORMER_CLAIM_FOR, former_limit) if in_office_done?
    Deputy.where(id: deputies).update_all(backfill_requested_at: Time.current)
    deputies.each_with_index { |deputy, i|
      FetchDeputyBackfillJob.set(wait: (i * spacing).seconds).perform_later(deputy.external_id)
    }
    deputies.size
  end

  def self.claimable(deputies, claim_for, limit)
    scope = deputies.where(backfill_completed_at: nil)
                    .where("backfill_requested_at IS NULL OR backfill_requested_at < ?", claim_for.ago)
                    .order(Arel.sql("backfill_requested_at ASC NULLS FIRST"), :id)
    (limit ? scope.limit(limit) : scope).to_a
  end

  # Nobody in office has history left to fetch, not counting what keeps failing.
  def self.in_office_done?
    failing = ExpenseMonth.where.not(failed_at: nil).where(failures: ExpenseMonth::GIVE_UP_AFTER..)
    Deputy.in_office.where(backfill_completed_at: nil, backfill_failures: ...StatsChain::MAX_BACKFILL_FAILURES)
          .where.not(id: failing.select(:deputy_id)).none?
  end
end
