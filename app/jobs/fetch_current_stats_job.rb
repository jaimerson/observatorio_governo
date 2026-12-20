# Starts the StatsChain: statistics for the current legislature, for every deputy. Makes no API call.
class FetchCurrentStatsJob < ApplicationJob
  queue_as :default

  def perform = StatsChain.start
end
