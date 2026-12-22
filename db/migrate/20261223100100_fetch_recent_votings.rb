# Data migration: starts the votes for this and last month (queued, never run here: a deploy's migration
# Job has five minutes). Older months are walked back by ScheduleVotingsBackfillJob.
class FetchRecentVotings < ActiveRecord::Migration[8.1]
  def up
    return unless Deputy.exists?

    FetchRecentVotingsJob.perform_later
  rescue StandardError => e
    say "could not queue the recent votings (#{e.class}: #{e.message}); the cron job will"
  end

  def down; end
end
