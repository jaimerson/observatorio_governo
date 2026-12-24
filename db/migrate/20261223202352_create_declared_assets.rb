# One line of the assets a candidate declared when registering (TSE "bem_candidato" files, see AssetImporter).
class CreateDeclaredAssets < ActiveRecord::Migration[8.1]
  def change
    create_table :declared_assets do |t|
      t.references :candidacy, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.integer :order_number, null: false
      t.integer :type_code, limit: 2
      t.string :type_name
      t.text :description
      t.bigint :value_cents, null: false, default: 0
      t.datetime :imported_at, null: false
      t.timestamps
    end

    add_index :declared_assets, %i[candidacy_id order_number], unique: true
  end
end
