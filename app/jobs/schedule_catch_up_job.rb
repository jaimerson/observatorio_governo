# Works through what was noted as missing, a batch per run so it neither floods Redis nor crowds out the daily chain
# and the backfill: deputies we don't have (UnknownDeputy), votings read before we recorded who was missing, voted
# bills whose authors were never read, and bill statuses to fetch again. Makes no API call itself.
class ScheduleCatchUpJob < ApplicationJob
  queue_as :default

  DEPUTIES = ENV.fetch("UNKNOWN_DEPUTIES_BATCH", 50).to_i
  DEPUTY_SPACING = 5.seconds
  RECORDS = 100
  RECORD_SPACING = 2.seconds

  def perform
    queue(FetchUnknownDeputyJob, UnknownDeputy.claim(DEPUTIES), DEPUTY_SPACING)
    queue(FetchVotingVotesJob, unrecorded_votings, RECORD_SPACING)
    queue(FetchPropositionAuthorsJob, unread_authors, RECORD_SPACING)
    queue(FetchPropositionStatusJob, stale_statuses, RECORD_SPACING)
  end

  private

  def unrecorded_votings
    Voting.voters_unrecorded.votes_not_failed_lately.newest_first.limit(RECORDS).pluck(:external_id)
  end

  def unread_authors
    ids = Proposition.authors_due.order(id: :desc).limit(RECORDS).pluck(:external_id)
    Proposition.where(external_id: ids).update_all(authors_requested_at: Time.current)
    ids
  end

  def stale_statuses
    ids = Proposition.recheck_due.order(:status_recheck_at, :id).limit(RECORDS).pluck(:external_id)
    Proposition.where(external_id: ids).update_all(status_recheck_at: 1.day.from_now)
    ids
  end

  def queue(job, ids, spacing)
    ids.each_with_index { |id, i| job.set(wait: i * spacing).perform_later(id) }
  end
end
