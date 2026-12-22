# Data migration: starts the statistics for this month (office periods, authored bills, this
# month's bill statuses and spending) for every deputy. It is what `rake fetch:stats` does, but
# queued as Sidekiq jobs instead of run here: a deploy's migration Job has five minutes, and
# the API calls for 500+ deputies take longer (and belong in jobs, not in a migration).
# The older history is then walked back a batch at a time by ScheduleStatsBackfillJob.
# A no-op without deputies (a fresh database): the daily chain starts the same pass.
class FetchCurrentMonthStats < ActiveRecord::Migration[8.1]
  def up
    return unless Deputy.exists?

    FetchCurrentStatsJob.perform_later
  rescue StandardError => e
    # Never block a deploy over this: the daily chain does the same.
    say "could not queue the current month's stats (#{e.class}: #{e.message}); the daily chain will"
  end

  def down; end
end
