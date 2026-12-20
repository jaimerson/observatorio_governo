# The history of one deputy: the status of bills from before this legislature and spending back to
# 2009 (the current legislature is StatsChain's pass over everyone). Makes no API call itself; it
# starts the deputy's :history chain, which ends when nothing older is left.
class FetchDeputyBackfillJob < ApplicationJob
  queue_as :default

  def perform(deputy_external_id)
    deputy = Deputy.find_by!(external_id: deputy_external_id)
    StatsChain.advance(deputy, window: :history)
  end
end
