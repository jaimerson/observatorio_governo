# GET /votacoes/{id}/votos: how every deputy voted in one voting. Only nominal votings have votes; when
# there are some of ours, the bills voted on are fetched next (FetchVotingDetailJob).
class FetchVotingVotesJob < ApplicationJob
  include CamaraApi

  queue_as :default

  after_discard { |job, _error| job.give_up }

  def perform(external_id)
    voting = Voting.find_by!(external_id: external_id)
    stored = VotingImporter.votes(voting, camara.voting_votes(external_id))
    FetchVotingDetailJob.perform_later(external_id) if stored.positive? && voting.detail_fetched_at.nil?
    VotingMonth.for(voting.voted_on.year, voting.voted_on.month).settle!
  end

  # Left for later (VotingMonth::RETRY_FAILED_AFTER); the month waits for it, the rest carries on.
  def give_up
    Voting.where(external_id: arguments.first).update_all(votes_failed_at: Time.current)
    IssueReporter.warn("voting votes gave up #{arguments.first}", fingerprint: "voting-votes-gave-up")
  end
end
