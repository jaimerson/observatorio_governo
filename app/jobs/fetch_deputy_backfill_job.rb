# The next batch of one deputy's history: the newest few months of spending not fetched yet and the
# status of the bills presented in them (see StatsChain). Makes no API call itself; it starts the
# deputy's :history chain, which ends with the batch. When nothing older is left the deputy is
# marked as done and ScheduleStatsBackfillJob stops queuing it.
class FetchDeputyBackfillJob < ApplicationJob
  queue_as :default

  def perform(deputy_external_id)
    deputy = Deputy.find_by!(external_id: deputy_external_id)
    StatsChain.advance(deputy, scope: StatsChain::Scope.new(:history, :auto))
  end
end
