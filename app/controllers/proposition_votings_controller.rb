# The full table of one voting (every deputy's vote), loaded when the visitor opens it on the bill's page.
class PropositionVotingsController < ApplicationController
  def show
    proposition = Proposition.find_by!(external_id: params[:proposition_id])
    voting = proposition.votings.find_by!(external_id: params[:id])
    @results = VotingResults.new(voting)
    @proposition = proposition
  end
end
