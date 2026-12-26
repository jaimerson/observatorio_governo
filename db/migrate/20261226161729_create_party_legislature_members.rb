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
  end
end
