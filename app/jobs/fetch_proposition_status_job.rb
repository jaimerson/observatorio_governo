# GET /proposicoes/{id}: where one bill stands, and a link to its full text (the list has neither).
class FetchPropositionStatusJob < ApplicationJob
  include CamaraApi
  include StatsChained

  queue_as :default

  def perform(external_id, chain_deputy: nil, chain_window: nil)
    PropositionImporter.status(Proposition.find_by!(external_id: external_id), camara.proposition(external_id))
    continue_chain(chain_deputy, chain_window)
  rescue Camara::NotFound
    Proposition.where(external_id: external_id).update_all(status_recheck_at: nil) # nothing to recheck
    raise
  end
end
