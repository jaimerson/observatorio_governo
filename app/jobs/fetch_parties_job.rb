# Fetches one page of GET /partidos and upserts it into parties. If the API says
# there is a next page, enqueues a job for it, so each API call is its own
# throttled, independently retryable unit of work.
class FetchPartiesJob < ApplicationJob
  include CamaraApi

  queue_as :default

  def perform(page = 1)
    body = camara.parties(page: page)
    rows = body.fetch("dados").map { |item| Party.attributes_from_api(item) }
    Party.upsert_all(rows, unique_by: :camara_id) if rows.any?

    next_page = body.fetch("links", []).any? { |link| link["rel"] == "next" }
    self.class.perform_later(page + 1) if next_page
  end
end
