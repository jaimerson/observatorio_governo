# GET /proposicoes/{id}: where one bill stands (the list endpoint doesn't say).
class FetchPropositionStatusJob < ApplicationJob
  include CamaraApi

  queue_as :default

  def perform(external_id)
    PropositionImporter.status(Proposition.find_by!(external_id: external_id), camara.proposition(external_id))
  end
end
