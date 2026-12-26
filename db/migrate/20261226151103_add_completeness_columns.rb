class AddCompletenessColumns < ActiveRecord::Migration[8.1]
  def change
    add_column :votings, :votes_missing, :bigint, array: true # nil: never recorded
    add_column :propositions, :authors_fetched_at, :datetime
  end
end
