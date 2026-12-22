# Data migration: starts the votes for this and last month (queued, never run here: a deploy's migration
# Job has five minutes). Older months are walked back by ScheduleVotingsBackfillJob.
# The job is queued with a delay: this runs before the new code is rolled out, and a Sidekiq pod still on the
# old release would fail on the unknown class. Five minutes leaves time for the new pods to start.
class FetchRecentVotings < ActiveRecord::Migration[8.1]
  def up
    return unless Deputy.exists?

    FetchRecentVotingsJob.set(wait: 5.minutes).perform_later
  rescue StandardError => e
    say "could not queue the recent votings (#{e.class}: #{e.message}); the cron job will pick it up"
  end

  def down; end
end
