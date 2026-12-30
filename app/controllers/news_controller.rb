# The outlets' latest articles. Reads only from our database.
class NewsController < ApplicationController
  rate_limit to: 120, within: 1.minute, name: "news", store: Rails.application.config.x.rate_limit_store,
             with: -> { head :too_many_requests }

  def index
    @view_model = NewsIndex.new(params.slice(:antes))
  end
end
