# The bills behind a deputy's "proposed" and "approved" figures. Reads only from our database.
class DeputyProjectsController < ApplicationController
  def index
    @deputy = Deputy.find(params[:deputy_id])
    @approved_only = params[:filtro] == "aprovados"
    @all_time = params[:periodo] == "todos"
    @legislature = Legislature.current

    bills = @deputy.propositions.projects
    bills = bills.presented_between(@legislature.period) if @legislature && !@all_time
    bills = bills.became_law if @approved_only
    @bills = Paginated.new(bills.order(presented_on: :desc, id: :desc), page: params[:pagina])
    @unchecked = bills.where(status_fetched_at: nil).count
  end
end
