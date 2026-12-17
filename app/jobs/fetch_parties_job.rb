# Fetches one page of GET /partidos and upserts it into parties. If the API says
# there is a next page, enqueues a job for it, so each API call is its own
# throttled, independently retryable unit of work. Runs daily (see the Sidekiq
# initializer) and on demand via `rails fetch:parties` (which does it inline).
class FetchPartiesJob < ApplicationJob
  include CamaraApi

  queue_as :default

  def perform(page = 1)
    body = camara.parties(page: page)
    Party.import_page(body)
    self.class.perform_later(page + 1) if Camara::Client.next_page?(body)
  end
end
