# GET /votacoes/{id}: the bills a voting was about, linked to our `propositions` (one row per bill).
class FetchVotingDetailJob < ApplicationJob
  include CamaraApi

  queue_as :default

  def perform(external_id)
    voting = Voting.find_by!(external_id: external_id)
    VotingImporter.detail(voting, camara.voting(external_id))
  end
end
