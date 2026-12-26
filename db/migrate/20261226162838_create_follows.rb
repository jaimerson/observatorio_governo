# What a user follows: exactly one of a deputy, a party or a state. Sensitive (it can reveal political opinions):
# never shown to anyone else, deleted with the account or when the consent is withdrawn.
class CreateFollows < ActiveRecord::Migration[8.1]
  def change
    create_table :follows do |t|
      t.references :user, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :deputy, foreign_key: { on_delete: :cascade }
      t.references :party, foreign_key: { on_delete: :cascade }
      t.references :state, foreign_key: { on_delete: :cascade }
      t.datetime :created_at, null: false
      t.check_constraint "num_nonnulls(deputy_id, party_id, state_id) = 1", name: "follows_one_target"
    end
    %i[deputy_id party_id state_id].each do |target|
      add_index :follows, [ :user_id, target ], unique: true, where: "#{target} IS NOT NULL"
    end
  end
end
