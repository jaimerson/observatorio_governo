class AddStatusRecheckToPropositions < ActiveRecord::Migration[8.1]
  def change
    add_column :propositions, :status_recheck_at, :datetime
    add_index :propositions, :status_recheck_at, where: "status_recheck_at IS NOT NULL"
  end
end
