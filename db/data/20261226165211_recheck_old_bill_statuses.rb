# Data migration (db/data, run after the rollout by `rake data:migrate`): bills that moved before the daily check of
# movements existed may have a stale status. Marks, once, those still open whose status is older than the first daily
# check reaches back; ScheduleCatchUpJob refreshes them a batch at a time. Database only.
class RecheckOldBillStatuses < DataMigration
  def up
    Proposition.projects.open_status.where(status_fetched_at: ...FetchMovedPropositionsJob::FIRST_REACH.days.ago)
               .update_all(status_recheck_at: Time.current)
  end
end
