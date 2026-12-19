# GET /partidos/{id}: today, just the party's leader.
class FetchPartyDetailJob < ApplicationJob
  include CamaraApi

  queue_as :default

  def perform(external_id)
    party = Party.find_by(external_id: external_id) or return
    PartyImporter.detail(party, camara.party(external_id))
  end
end
