class CreateLegislatures < ActiveRecord::Migration[8.1]
  def change
    create_table :legislatures do |t|
      t.integer :external_id, null: false # "id" in /legislaturas (e.g. 57)
      t.date :starts_on, null: false      # "dataInicio"
      t.date :ends_on, null: false        # "dataFim"

      t.timestamps
    end
    add_index :legislatures, :external_id, unique: true
  end
end
