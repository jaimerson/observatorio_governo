# Queues the next slice of the statistics history, a little at a time (every few minutes, see
# the schedule), so the long past trickles in without hogging the shared API budget. The
# current legislature is not its business: StatsChain fetches that, for everyone, first.
# This job covers what came before it:
#   1. the status of each older bill,
#   2. spending in months before this legislature, newest month first.
# Does not call the API itself. Slices are small and each job is staggered just under the
# throttle's rate. STATS_BATCH sizes each step.
class ScheduleStatsBackfillJob < ApplicationJob
  queue_as :default

  def perform
    batch = ENV.fetch("STATS_BATCH", 60).to_i
    @step = Camara::Client.default_throttle.interval * 1.2
    @queued = 0
    boundary = ExpensePlan.boundary

    bills = Proposition.needing_status.where("presented_on < ? OR presented_on IS NULL", boundary).limit(batch).to_a
    Proposition.claim(bills)
    bills.each { |bill| queue_fetch(FetchPropositionStatusJob, bill.external_id) }

    ExpensePlan.call(limit: batch, window: :history).each do |item|
      ExpenseMonth.claim(item.deputy, item.year, item.month)
      queue_fetch(FetchExpensesJob, item.deputy.external_id, item.year, item.month)
    end
  end

  private

  def queue_fetch(job, *arguments)
    job.set(wait: (@queued * @step).seconds).perform_later(*arguments)
    @queued += 1
  end
end
