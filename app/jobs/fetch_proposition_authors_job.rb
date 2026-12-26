# GET /proposicoes/{id}/autores: the deputies who signed a bill that was voted on, including ones we don't have.
class FetchPropositionAuthorsJob < ApplicationJob
  include CamaraApi

  queue_as :default

  def perform(external_id)
    proposition = Proposition.find_by(external_id: external_id) or return
    PropositionImporter.authors(proposition, camara.proposition_authors(external_id))
  end
end
