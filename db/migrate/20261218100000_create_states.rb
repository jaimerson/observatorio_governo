class CreateStates < ActiveRecord::Migration[8.1]
  def change
    create_table :states do |t|
      t.integer :external_id, null: false  # "cod" in /referencias/uf
      t.string :abbreviation, null: false  # "sigla", e.g. "SP"
      t.string :name, null: false          # "nome"

      t.timestamps
    end
    add_index :states, :external_id, unique: true
    add_index :states, :abbreviation, unique: true
  end
end
