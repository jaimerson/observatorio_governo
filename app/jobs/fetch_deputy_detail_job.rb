# GET /deputados/{id}: full personal and office data for one deputy.
class FetchDeputyDetailJob < ApplicationJob
  include CamaraApi

  queue_as :default

  def perform(external_id)
    CheckDeputyPhotoJob.enqueue_for(DeputyImporter.detail(camara.deputy(external_id)))
  end
end
