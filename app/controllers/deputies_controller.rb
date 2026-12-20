class DeputiesController < ApplicationController
  def index
    @index = DeputiesIndex.new(index_params)
  end

  # HTML fragment for the autocomplete dropdown (see the autocomplete Stimulus controller).
  def suggestions
    @deputies = DeputySearch.suggest(params.permit(:q)[:q])
    render layout: false
  end

  def show
    deputy = Deputy.includes(:party, :state, :legislature, :birth_state, :led_party).find(params[:id])
    @deputy = DeputyDecorator.new(deputy, view_context)
  end

  private

  # Only the search parameters (not locale, controller, action...).
  def index_params
    params.slice(:q, :uf, :partido, :pagina).permit(:q, :uf, :partido, :pagina)
  end
end
