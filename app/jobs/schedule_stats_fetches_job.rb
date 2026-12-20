# Queues the next slice of the statistics sources, a little at a time (every few minutes, see
# the schedule), so the long history trickles in without hogging the shared API budget:
#   1. deputies' office periods (needed to know which months to fetch),
#   2. their authored bills,
#   3. each bill's status,
#   4. monthly spending, newest month first.
# Does not call the API itself. Slices are small and each job is staggered just under the
# throttle's rate. STATS_BATCH sizes steps 3 and 4.
class ScheduleStatsFetchesJob < ApplicationJob
  queue_as :default

  HISTORY_BATCH = 100
  PROPOSITIONS_BATCH = 50

  def perform
    batch = ENV.fetch("STATS_BATCH", 60).to_i
    @step = Camara::Client.default_throttle.interval * 1.2
    @queued = 0

    deputies = Deputy.needing_history.order(:id).limit(HISTORY_BATCH).to_a
    Deputy.where(id: deputies).update_all(history_requested_at: Time.current)
    deputies.each { |deputy| queue_fetch(FetchDeputyHistoryJob, deputy.external_id) }

    deputies = Deputy.needing_propositions.order(:id).limit(PROPOSITIONS_BATCH).to_a
    Deputy.where(id: deputies).update_all(propositions_requested_at: Time.current)
    deputies.each { |deputy| queue_fetch(FetchDeputyPropositionsJob, deputy.external_id) }

    propositions = Proposition.needing_status.limit(batch).to_a
    Proposition.claim(propositions)
    propositions.each { |proposition| queue_fetch(FetchPropositionStatusJob, proposition.external_id) }

    ExpensePlan.call(limit: batch).each do |item|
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
