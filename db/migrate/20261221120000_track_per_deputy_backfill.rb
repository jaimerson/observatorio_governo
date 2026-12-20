class TrackPerDeputyBackfill < ActiveRecord::Migration[8.1]
  def change
    # The history before this legislature is fetched one deputy at a time (FetchDeputyBackfillJob):
    # requested = a job was queued, completed = nothing older is left to fetch.
    add_column :deputies, :backfill_requested_at, :datetime
    add_column :deputies, :backfill_completed_at, :datetime

    # Slices of the history are no longer claimed per month or per bill.
    remove_column :expense_months, :requested_at, :datetime
    remove_column :propositions, :status_requested_at, :datetime
  end
end
