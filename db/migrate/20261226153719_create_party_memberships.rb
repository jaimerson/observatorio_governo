# Which party each deputy belonged to, and when (PartyMembershipImporter, from the deputy's history).
class CreatePartyMemberships < ActiveRecord::Migration[8.1]
  def change
    create_table :party_memberships do |t|
      t.references :deputy, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.string :party_identifier, null: false
      t.integer :party_external_id # the API's id; parties that no longer exist aren't in our parties table
      t.date :started_on, null: false
      t.date :ended_on, null: false
    end

    add_index :party_memberships, %i[deputy_id started_on], unique: true
    add_index :party_memberships, :party_identifier
  end
end
