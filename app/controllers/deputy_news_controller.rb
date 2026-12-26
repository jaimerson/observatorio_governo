# The articles about a deputy. Reads only from our database.
class DeputyNewsController < ApplicationController
  rate_limit to: 120, within: 1.minute, name: "news", store: Rails.application.config.x.rate_limit_store,
             with: -> { head :too_many_requests }

  def index
    @view_model = DeputyNewsViewModel.new(Deputy.find(params[:deputy_id]), params.slice(:pagina))
  end
end
