# GET /votacoes/{id}: the bills a voting was about, linked to our `propositions` (one row per bill). The status
# of a project we had no record of is fetched next, so its page can say where it stands.
class FetchVotingDetailJob < ApplicationJob
  include CamaraApi

  queue_as :default

  after_discard { |job, _error| job.give_up }

  def perform(external_id)
    voting = Voting.find_by!(external_id: external_id)
    VotingImporter.detail(voting, camara.voting(external_id)).each do |proposition_id|
      FetchPropositionStatusJob.perform_later(proposition_id)
    end
    voting.propositions.where(authors_fetched_at: nil).pluck(:external_id).each do |proposition_id|
      FetchPropositionAuthorsJob.perform_later(proposition_id)
    end
    VotingMonth.for(voting.voted_on.year, voting.voted_on.month).settle!
  end

  # Left for later: the month's next listing queues it again once VotingMonth::RETRY_FAILED_AFTER has passed.
  def give_up
    Voting.where(external_id: arguments.first).update_all(detail_failed_at: Time.current)
    IssueReporter.warn("voting detail gave up #{arguments.first}", fingerprint: "voting-detail-gave-up")
  end
end
