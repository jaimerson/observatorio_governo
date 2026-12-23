# Keeps this month's and last month's votings fresh (newest first). Makes no API call itself: it starts
# a FetchVotingsJob per month, which lists the month's votings and queues the votes of each.
class FetchRecentVotingsJob < ApplicationJob
  queue_as :default

  def perform
    VotingPlan.recent.each { |year, month| FetchVotingsJob.perform_later(year, month) }
  end
end
