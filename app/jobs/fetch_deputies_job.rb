# GET /deputados, one page per job. When the list is complete, queues the detail
# fetches (party leaders, and deputies whose details are missing or a week old).
class FetchDeputiesJob < ApplicationJob
  include PaginatedFetch

  private

  def fetch_page(page) = camara.deputies(page: page)
  def import(body) = DeputyImporter.page(body)

  # Detail jobs are staggered at just under the throttle's rate, so they don't all
  # fight for the same slot and bounce through Throttled retries.
  def after_last_page
    step = Camara::Client.default_throttle.interval * 1.2
    ids = [
      *Party.order(:id).pluck(:external_id).map { |id| [ FetchPartyDetailJob, id ] },
      *Deputy.needing_details.order(:id).pluck(:external_id).map { |id| [ FetchDeputyDetailJob, id ] }
    ]
    ids.each_with_index do |(job, id), i|
      job.set(wait: (i * step).seconds).perform_later(id)
    end

    # Who sat in each legislature (for the years in service), alongside the details.
    FetchLegislatureMembersJob.set(wait: (ids.size * step).seconds).perform_later

    # New deputies arrive with their CPF, which ties them to their candidacies (assets declared to the TSE).
    LinkCandidaciesJob.set(wait: (ids.size * step + 60).seconds).perform_later

    # Bills that moved since the last run get their status again, whoever wrote them.
    FetchMovedPropositionsJob.set(wait: (ids.size * step).seconds).perform_later

    # Then the statistics of the current legislature, for everyone (a chain, see StatsChain).
    FetchCurrentStatsJob.set(wait: (ids.size * step).seconds).perform_later
  end
end
