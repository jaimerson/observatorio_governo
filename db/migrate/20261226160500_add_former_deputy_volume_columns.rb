class AddFormerDeputyVolumeColumns < ActiveRecord::Migration[8.1]
  def change
    add_column :unknown_deputies, :failures, :integer, null: false, default: 0
    add_column :expense_months, :failures, :integer, null: false, default: 0
    add_column :deputies, :backfill_failures, :integer, null: false, default: 0
    add_column :propositions, :authors_requested_at, :datetime

    add_index :deputies, :situation
    add_index :unknown_deputies, :requested_at, where: "resolved_at IS NULL"
    add_index :votings, :id, where: "cardinality(votes_missing) > 0", name: "index_votings_with_missing_voters"
    add_index :votings, :registered_at, where: "votes_missing IS NULL AND votes_total IS NOT NULL",
                                        name: "index_votings_with_voters_unrecorded"
  end
end
