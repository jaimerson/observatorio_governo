# The full table of one voting (every deputy's vote), loaded when the visitor opens it on the bill's page.
class PropositionVotingsController < ApplicationController
  rate_limit to: 120, within: 1.minute, name: "voting_tables", store: Rails.application.config.x.rate_limit_store,
             with: -> { head :too_many_requests }

  def show
    @proposition = Proposition.find_by!(external_id: params[:proposition_id])
    @view_model = VotingResults.new(@proposition.votings.find_by!(external_id: params[:id]))
  end
end
