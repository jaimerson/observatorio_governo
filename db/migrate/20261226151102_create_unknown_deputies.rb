class CreateUnknownDeputies < ActiveRecord::Migration[8.1]
  def change
    create_table :unknown_deputies do |t|
      t.bigint :external_id, null: false
      t.bigint :legislature_ids, array: true, null: false, default: []
      t.bigint :proposition_ids, array: true, null: false, default: []
      t.datetime :requested_at
      t.datetime :failed_at
      t.datetime :resolved_at
      t.timestamps
    end
    add_index :unknown_deputies, :external_id, unique: true
  end
end
