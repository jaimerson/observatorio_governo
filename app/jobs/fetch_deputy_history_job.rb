# GET /deputados/{id}/historico: when the deputy was in office.
class FetchDeputyHistoryJob < ApplicationJob
  include CamaraApi

  queue_as :default

  def perform(external_id)
    OfficePeriodImporter.history(Deputy.find_by!(external_id: external_id), camara.deputy_history(external_id))
  end
end
