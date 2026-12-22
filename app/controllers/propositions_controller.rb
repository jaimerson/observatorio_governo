# A bill: its facts, authors and how the deputies voted on it. Reads only from our database.
class PropositionsController < ApplicationController
  rate_limit to: 120, within: 1.minute, name: "propositions", store: Rails.application.config.x.rate_limit_store,
             with: -> { head :too_many_requests }

  def index
    @view_model = PropositionsIndex.new(params.slice(:q, :pagina))
  end

  def show
    @view_model = PropositionViewModel.new(Proposition.find_by!(external_id: params[:id]))
  end
end
