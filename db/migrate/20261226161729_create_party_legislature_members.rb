# Who was a member of each party at some point in each legislature (GET /partidos/{id}/membros), for the size of the
# bench over time. Deputies are kept by the API's id: most of them are not in our deputies table.
class CreatePartyLegislatureMembers < ActiveRecord::Migration[8.1]
  def change
    create_table :party_legislature_members do |t|
      t.references :party, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.integer :legislature_number, null: false
      t.integer :deputy_external_id, null: false
    end
    add_index :party_legislature_members, %i[party_id legislature_number deputy_external_id], unique: true

    # Which lists were fetched, empty ones included, so that a failed one is asked for again.
    create_table :party_member_fetches do |t|
      t.references :party, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.integer :source_external_id, null: false # the party's id the list was asked under
      t.integer :legislature_number, null: false
      t.datetime :fetched_at, null: false
    end
    add_index :party_member_fetches, %i[party_id source_external_id legislature_number], unique: true
  end
end
