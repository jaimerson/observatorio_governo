class AddLeaderToParties < ActiveRecord::Migration[8.1]
  def change
    add_reference :parties, :leader, foreign_key: { to_table: :deputies, on_delete: :nullify }
  end
end
