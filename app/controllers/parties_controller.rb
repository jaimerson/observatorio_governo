# The parties and each one's page. Reads only from our database.
class PartiesController < ApplicationController
  rate_limit to: 120, within: 1.minute, name: "parties", store: Rails.application.config.x.rate_limit_store,
             with: -> { head :too_many_requests }

  def index
    @view_model = PartiesIndex.new
  end

  def show
    build_view_model(params.slice(:uf)) { |successor| party_path(successor) }
  end

  # All of a party's bills, by year and type.
  def propositions
    build_view_model(params.slice(:ano, :tipo, :pagina)) { |successor| propositions_party_path(successor) }
  end

  private

  # An earlier name of a renamed party has no page of its own: it redirects to the current name's.
  def build_view_model(filters)
    party = Party.find(params[:id])
    successor = party.successor
    return redirect_to yield(successor), status: :moved_permanently if successor

    @view_model = PartyViewModel.new(party, filters)
  end
end
