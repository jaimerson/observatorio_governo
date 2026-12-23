# Data migration (db/data, run after the rollout by `rake data:migrate`): starts the votes of this and last
# month (queued as Sidekiq jobs, not run here). Older months are walked back by ScheduleVotingsBackfillJob.
# A no-op without deputies (a fresh database): the cron job starts the same pass.
class FetchRecentVotings < DataMigration
  def up
    return unless Deputy.exists?

    FetchRecentVotingsJob.perform_later
  end
end
