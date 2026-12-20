# For jobs that import a paginated list endpoint. Each job makes exactly one API
# call (one page), then enqueues the next page, or `after_last_page` when done.
#
# Including jobs define:
#   fetch_page(page) -> parsed response body (via `camara`)
#   import(body)     -> persists it (idempotent)
#   after_last_page  -> optional follow-up work (chaining the next resource)
module PaginatedFetch
  extend ActiveSupport::Concern

  included do
    include CamaraApi
    queue_as :default
  end

  def perform(page = 1)
    body = fetch_page(page)
    import(body)
    if Camara::Client.next_page?(body)
      self.class.perform_later(page + 1)
    else
      after_last_page
    end
  end

  private

  def after_last_page; end
end
