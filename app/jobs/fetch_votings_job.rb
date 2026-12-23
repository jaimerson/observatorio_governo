# GET /votacoes for one month, one page per job; on the last page queues the votes of every voting of the
# month that has none yet (FetchVotingVotesJob), and the bills of the roll calls whose bills are missing.
# Idempotent: a voting is one row however often it is listed.
class FetchVotingsJob < ApplicationJob
  include CamaraApi

  queue_as :default

  SPACING = 0.2 # seconds between the votes jobs, so a month's hundreds of votings don't queue up at once

  after_discard { |job, _error| job.give_up }

  def perform(year, month, page = 1)
    voting_month = VotingMonth.for(year, month)
    body = camara.votings(from: voting_month.first_day, to: voting_month.last_day, page: page)
    VotingImporter.listing(body)

    if Camara::Client.next_page?(body)
      self.class.perform_later(year, month, page + 1)
    else
      voting_month.update!(listed_at: Time.current, completed_at: nil, failed_at: nil)
      queue_votes(voting_month)
    end
  end

  # The month could not be listed: left alone for a while (VotingMonth::RETRY_FAILED_AFTER).
  def give_up
    year, month = arguments
    VotingMonth.for(year, month).update!(failed_at: Time.current)
    IssueReporter.warn("votings month gave up #{month}-#{year}", fingerprint: "votings-month-gave-up")
  end

  private

  # The votes still missing, and the bills of the roll calls whose bills are (a failed one is retried later).
  def queue_votes(voting_month)
    votings = voting_month.votings
    jobs = votings.votes_pending.votes_not_failed_lately.newest_first.pluck(:external_id)
                  .map { |id| [ FetchVotingVotesJob, id ] }
    jobs += votings.details_pending.detail_not_failed_lately.newest_first.pluck(:external_id)
                   .map { |id| [ FetchVotingDetailJob, id ] }
    jobs.each_with_index { |(job, id), i| job.set(wait: (i * SPACING).seconds).perform_later(id) }
    voting_month.settle! if jobs.empty?
  end
end
