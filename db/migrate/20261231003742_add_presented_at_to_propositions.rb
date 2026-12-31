# When a bill was presented, to the minute. presented_on stays the date everything counts by.
class AddPresentedAtToPropositions < ActiveRecord::Migration[8.1]
  def change
    add_column :propositions, :presented_at, :datetime
    add_column :propositions, :presented_at_requested_at, :datetime
    add_index :propositions, :id, where: "presented_at IS NULL", name: "index_propositions_without_presented_at"
  end
end
