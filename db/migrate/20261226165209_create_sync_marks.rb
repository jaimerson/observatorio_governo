class CreateSyncMarks < ActiveRecord::Migration[8.1]
  def change
    create_table :sync_marks do |t|
      t.string :name, null: false
      t.date :reached_on, null: false
      t.timestamps
    end
    add_index :sync_marks, :name, unique: true
  end
end
