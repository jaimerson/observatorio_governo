# More of GET /partidos/{id}: the party's electoral number and how many members it has in the legislature.
class AddDetailsToParties < ActiveRecord::Migration[8.1]
  def change
    add_column :parties, :electoral_number, :integer
    add_column :parties, :members_count, :integer # "totalMembros": members now
    add_column :parties, :sworn_in_count, :integer # "totalPosse": took office in the legislature
  end
end
