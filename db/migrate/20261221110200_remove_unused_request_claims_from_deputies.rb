class RemoveUnusedRequestClaimsFromDeputies < ActiveRecord::Migration[8.1]
  def change
    # The current-legislature pass is a chain (one job in flight), so deputies need no claims.
    remove_column :deputies, :history_requested_at, :datetime
    remove_column :deputies, :propositions_requested_at, :datetime
  end
end
