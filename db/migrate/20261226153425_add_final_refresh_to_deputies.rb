class AddFinalRefreshToDeputies < ActiveRecord::Migration[8.1]
  def change
    add_column :deputies, :left_at, :datetime
    add_column :deputies, :final_refreshed_at, :datetime
  end
end
