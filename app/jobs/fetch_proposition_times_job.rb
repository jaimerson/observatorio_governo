# GET /proposicoes?id=...: the time of presentation of bills stored without one (a batch, one call).
class FetchPropositionTimesJob < ApplicationJob
  include CamaraApi

  queue_as :default

  def perform(external_ids) = PropositionImporter.times(camara.propositions(external_ids))
end
