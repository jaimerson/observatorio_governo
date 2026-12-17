class CreateParties < ActiveRecord::Migration[8.1]
  def change
    create_table :parties do |t|
      t.integer :camara_id, null: false # id in the Câmara open-data API
      t.string :acronym, null: false    # "sigla"
      t.string :name, null: false       # "nome"
      t.string :uri                     # canonical API URL of the resource

      t.timestamps
    end
    add_index :parties, :camara_id, unique: true
  end
end
