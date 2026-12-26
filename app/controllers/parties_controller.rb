# The parties and each one's page. Reads only from our database.
class PartiesController < ApplicationController
  rate_limit to: 120, within: 1.minute, name: "parties", store: Rails.application.config.x.rate_limit_store,
             with: -> { head :too_many_requests }

  def index
    @view_model = PartiesIndex.new
  end

  def show
    @view_model = PartyViewModel.new(Party.find(params[:id]), params.slice(:uf, :ano, :tipo, :pagina))
  end
end
