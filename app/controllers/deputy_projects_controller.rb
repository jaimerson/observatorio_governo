# The bills behind a deputy's "proposed" and "approved" figures. Reads only from our database.
class DeputyProjectsController < ApplicationController
  def index
    @view_model = DeputyProjectsViewModel.new(Deputy.find(params[:deputy_id]), params.slice(:filtro, :periodo, :pagina))
  end
end
