# Walks the votings back a few months at a time, newest first (see VotingPlan): every run queues the next
# months that are not complete, not being worked on and not failed lately. Makes no API call itself.
# VOTINGS_BACKFILL_MONTHS sets how many months per run (default 3).
class ScheduleVotingsBackfillJob < ApplicationJob
  queue_as :default

  def perform
    self.class.queue_months(ENV.fetch("VOTINGS_BACKFILL_MONTHS", 3).to_i)
  end

  def self.queue_months(limit)
    months = VotingPlan.next_months(limit)
    months.each do |year, month|
      VotingMonth.for(year, month).update!(requested_at: Time.current)
      FetchVotingsJob.perform_later(year, month)
    end
    months.size
  end
end
