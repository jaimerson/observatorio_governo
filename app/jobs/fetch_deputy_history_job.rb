# GET /deputados/{id}/historico: when the deputy was in office.
class FetchDeputyHistoryJob < ApplicationJob
  include CamaraApi
  include StatsChained

  queue_as :default

  def perform(external_id, chain_deputy: nil, chain_window: nil)
    OfficePeriodImporter.history(Deputy.find_by!(external_id: external_id), camara.deputy_history(external_id))
    continue_chain(chain_deputy, chain_window)
  end
end
