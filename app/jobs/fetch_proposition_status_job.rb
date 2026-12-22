# GET /proposicoes/{id}: where one bill stands, and a link to its full text (the list has neither).
class FetchPropositionStatusJob < ApplicationJob
  include CamaraApi
  include StatsChained

  queue_as :default

  def perform(external_id, chain_deputy: nil, chain_window: nil)
    PropositionImporter.status(Proposition.find_by!(external_id: external_id), camara.proposition(external_id))
    continue_chain(chain_deputy, chain_window)
  end
end
