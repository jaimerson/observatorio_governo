# GET /legislaturas, one page per job.
class FetchLegislaturesJob < ApplicationJob
  include PaginatedFetch

  private

  def fetch_page(page) = camara.legislatures(page: page)
  def import(body) = LegislatureImporter.page(body)
  def after_last_page = FetchPartiesJob.perform_later
end
