class CreateParties < ActiveRecord::Migration[8.1]
  def change
    create_table :parties do |t|
      t.integer :external_id, null: false # the API's own id
      t.string :identifier, null: false   # "sigla"; not always an acronym (e.g. AVANTE)
      t.string :name, null: false         # "nome"
      t.string :uri                       # canonical API URL of the resource

      t.timestamps
    end
    add_index :parties, :external_id, unique: true
  end
end
