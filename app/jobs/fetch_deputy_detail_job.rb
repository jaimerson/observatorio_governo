# GET /deputados/{id}: full personal and office data for one deputy.
class FetchDeputyDetailJob < ApplicationJob
  include CamaraApi

  queue_as :default

  def perform(external_id)
    deputy = DeputyImporter.detail(camara.deputy(external_id))
    # Someone who just left still has an open stretch in office: close it now, not at the next weekly refresh.
    return unless deputy.saved_change_to_situation?(from: Deputy::IN_OFFICE)

    FetchDeputyHistoryJob.perform_later(external_id)
  end
end
