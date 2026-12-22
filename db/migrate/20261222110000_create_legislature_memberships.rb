# Which legislatures each deputy sat in (GET /deputados?idLegislatura=N). The deputy's own history
# (/historico) is missing the older mandates, so terms, the first legislature and the months
# spending is expected for come from here.
class CreateLegislatureMemberships < ActiveRecord::Migration[8.1]
  def change
    create_table :legislature_memberships do |t|
      t.references :deputy, null: false, foreign_key: true
      t.references :legislature, null: false, foreign_key: true
      t.timestamps
    end
    add_index :legislature_memberships, %i[deputy_id legislature_id], unique: true
    add_column :legislatures, :members_fetched_at, :datetime
  end
end
