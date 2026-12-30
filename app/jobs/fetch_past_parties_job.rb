# Every party that ever had deputies (GET /partidos since the Câmara's start), one page per job. Follows
# FetchPartiesJob in the daily chain: the ones it did not list have no seat now.
class FetchPastPartiesJob < ApplicationJob
  include PaginatedFetch

  private

  def fetch_page(page) = camara.parties(page: page, since: Party::EARLIEST_DATE)
  def import(body) = PartyImporter.past_page(body)
  def after_last_page = FetchDeputiesJob.perform_later
end
