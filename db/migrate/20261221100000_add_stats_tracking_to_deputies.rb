class AddStatsTrackingToDeputies < ActiveRecord::Migration[8.1]
  def change
    # *_requested_at: a job was queued (so the scheduler doesn't queue it twice);
    # *_fetched_at: the data arrived.
    add_column :deputies, :history_requested_at, :datetime
    add_column :deputies, :history_fetched_at, :datetime
    add_column :deputies, :propositions_requested_at, :datetime
    add_column :deputies, :propositions_fetched_at, :datetime
  end
end
