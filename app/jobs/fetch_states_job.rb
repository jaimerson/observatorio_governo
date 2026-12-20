# GET /referencias/uf (not paginated). Start of the daily chain:
# states -> legislatures -> parties -> deputies -> details.
class FetchStatesJob < ApplicationJob
  include CamaraApi

  queue_as :default

  def perform
    StateImporter.all(camara.states)
    FetchLegislaturesJob.perform_later
  end
end
