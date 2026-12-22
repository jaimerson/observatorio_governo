# The documents behind a deputy's spending figure, month by month. Reads only from our database.
class DeputyExpensesController < ApplicationController
  def index
    @view_model = DeputyExpensesViewModel.new(Deputy.find(params[:deputy_id]), params.slice(:ano, :mes, :pagina))
  end
end
