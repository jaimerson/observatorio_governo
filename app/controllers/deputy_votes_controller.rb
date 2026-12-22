# Older votes of a deputy, a page at a time ("load more" on his page, as a Turbo Frame). Reads only from our database.
class DeputyVotesController < ApplicationController
  rate_limit to: 120, within: 1.minute, name: "votes", store: Rails.application.config.x.rate_limit_store,
             with: -> { head :too_many_requests }

  def index
    @view_model = DeputyVotesViewModel.new(Deputy.find(params[:deputy_id]), params.slice(:pagina))
  end
end
