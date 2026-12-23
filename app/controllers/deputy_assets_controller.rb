# The assets a deputy declared to the electoral court when running, election by election. Reads only from our database.
class DeputyAssetsController < ApplicationController
  def index
    @view_model = DeputyAssetsViewModel.new(Deputy.find(params[:deputy_id]), params.slice(:ano))
    @view_model.declaration # a year we have no declaration for is a 404, decided before the view starts
  end
end
