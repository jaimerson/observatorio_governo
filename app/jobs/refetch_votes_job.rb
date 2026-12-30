# Fetches again the votes of the votings whose missing voters have since been created (Voting.ready_to_refetch).
# Makes no API call itself; a voting stops matching once its votes are in.
class RefetchVotesJob < ApplicationJob
  queue_as :default

  BATCH = 500
  SPACING = 0.2

  def perform
    votings = Voting.ready_to_refetch.votes_not_failed_lately.newest_first.limit(BATCH)
    votings.pluck(:external_id).each_with_index do |id, i|
      FetchVotingVotesJob.set(wait: (i * SPACING).seconds).perform_later(id)
    end
  end
end
