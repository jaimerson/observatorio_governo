# Every party that ever had deputies (GET /partidos since the Câmara's start), one page per job. Runs beside the
# daily chain (see FetchPartiesJob), which does not wait for it: the ones it did not list have no seat now.
# With `refetch_partyless`, the former deputies we have no party for are read again once all parties are in.
class FetchPastPartiesJob < ApplicationJob
  include PaginatedFetch

  TRY_AGAIN_IN = 1.hour
  # A quarter of the request budget, so that other jobs keep running.
  SPACING = 2.seconds

  # The daily run comes again tomorrow; the one-off refetch must not be lost.
  after_discard do |job, _error|
    job.class.set(wait: TRY_AGAIN_IN).perform_later(*job.arguments) if job.refetch_partyless?
  end

  def refetch_partyless? = arguments.last.is_a?(Hash) && arguments.last[:refetch_partyless].present?

  private

  def fetch_page(page) = camara.parties(page: page, since: Party::EARLIEST_DATE)
  def import(body) = PartyImporter.past_page(body)

  def after_last_page
    return unless options[:refetch_partyless]

    ids = Deputy.not_active.where(party_id: nil).where.not(details_fetched_at: nil).order(:id).pluck(:external_id)
    ids.each_with_index { |id, i| FetchDeputyDetailJob.set(wait: i * SPACING).perform_later(id) }
  end
end
