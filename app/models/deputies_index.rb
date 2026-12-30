# Everything the deputies index page shows, built from the whitelisted request params
# (q, uf, partido, pagina) so the controller and view deal with one object instead of
# a handful of instance variables. Reads only from our database/search index.
class DeputiesIndex
  delegate :query, :state, :party, :to_params, to: :search

  def initialize(params)
    @search = DeputySearch.new(query: params[:q], state: params[:uf], party: params[:partido], page: params[:pagina])
  end

  def page = @search.results
  def states = @states ||= State.alphabetical.to_a
  def parties = @parties ||= Party.with_members.order(:identifier).to_a

  private

  attr_reader :search
end
