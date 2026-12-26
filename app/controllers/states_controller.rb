# The states and each one's page. Reads only from our database.
class StatesController < ApplicationController
  rate_limit to: 120, within: 1.minute, name: "states", store: Rails.application.config.x.rate_limit_store,
             with: -> { head :too_many_requests }

  def index
    @states = State.alphabetical.to_a
    @counts = Deputy.where(situation: PartyViewModel::IN_OFFICE).group(:state_id).count
  end

  def show
    state = State.find_by!(abbreviation: params[:id].to_s.upcase)
    @view_model = StateViewModel.new(state, params.slice(:partido, :ano, :tipo, :pagina))
    @followed = followed?(state)
  end
end
