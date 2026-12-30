# GET /partidos, one page per job. Part of the daily chain (see FetchStatesJob)
# and runnable on its own; `rails fetch:parties` does the same inline.
class FetchPartiesJob < ApplicationJob
  include PaginatedFetch

  private

  def fetch_page(page) = camara.parties(page: page)
  def import(body) = PartyImporter.page(body)

  def after_last_page
    FetchPastPartiesJob.perform_later # beside the chain: its failure must not stop the rest
    FetchDeputiesJob.perform_later
  end
end
