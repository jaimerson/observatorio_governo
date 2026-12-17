class DeputiesController < ApplicationController
  def index
    @search = DeputySearch.new(query: params[:q], state: params[:uf], party: params[:partido], page: params[:pagina])
    @page = @search.results
    @states = State.alphabetical
    @parties = Party.order(:identifier)
  end

  # HTML fragment for the autocomplete dropdown (see the autocomplete Stimulus controller).
  def suggestions
    @deputies = DeputySearch.suggest(params[:q])
    render layout: false
  end

  def show
    @deputy = Deputy.includes(:party, :state, :legislature, :birth_state, :led_party).find(params[:id])
  end
end
