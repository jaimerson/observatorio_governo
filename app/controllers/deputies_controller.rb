class DeputiesController < ApplicationController
  # Autocomplete fires per keystroke (debounced) and each call queries Elasticsearch.
  # Per client IP; the limits are far above normal use.
  rate_limit to: 60, within: 1.minute, only: :suggestions, name: "suggestions",
             store: Rails.application.config.x.rate_limit_store, with: -> { rate_limited(fragment: true) }
  rate_limit to: 120, within: 1.minute, only: %i[index show], name: "pages",
             store: Rails.application.config.x.rate_limit_store, with: -> { rate_limited }

  def index
    @index = DeputiesIndex.new(index_params)
  end

  # HTML fragment for the autocomplete dropdown (see the autocomplete Stimulus controller).
  def suggestions
    @deputies = DeputySearch.suggest(params.permit(:q)[:q])
    render layout: false
  end

  def show
    @page = DeputyPageQuery.call(params[:id], user_id: current_user&.id) # everything the page shows, in one query
    private_page if current_user
    @deputy = DeputyDecorator.new(@page.deputy, view_context)
    @stats = DeputyStatsDecorator.new(@page.stats, view_context)
  end

  private

  def rate_limited(fragment: false)
    response.set_header("Retry-After", "60")
    return head(:too_many_requests) if fragment

    @code = 429
    response.set_header("X-Robots-Tag", "noindex")
    render "errors/show", status: :too_many_requests
  end

  # Only the search parameters (not locale, controller, action...).
  def index_params
    params.slice(:q, :uf, :partido, :pagina).permit(:q, :uf, :partido, :pagina)
  end
end
