class CreatePropositions < ActiveRecord::Migration[8.1]
  def change
    # Bills (PL, PEC...) authored or co-authored by deputies, from GET /proposicoes.
    # The list has no status, so it is fetched one proposition at a time (spaced out).
    create_table :propositions do |t|
      t.integer :external_id, null: false
      t.string :type_code, null: false
      t.integer :number
      t.integer :year
      t.date :presented_on
      t.text :summary
      t.integer :status_code
      t.string :status_description
      t.datetime :status_requested_at
      t.datetime :status_fetched_at
      t.timestamps
    end
    add_index :propositions, :external_id, unique: true
    add_index :propositions, :presented_on
    add_index :propositions, :status_code

    create_table :proposition_authorships do |t|
      t.references :deputy, null: false, foreign_key: true
      t.references :proposition, null: false, foreign_key: true
      t.timestamps
    end
    add_index :proposition_authorships, %i[deputy_id proposition_id], unique: true
  end
end
