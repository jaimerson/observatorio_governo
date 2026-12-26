class AddListedAtToDeputies < ActiveRecord::Migration[8.1]
  def change
    add_column :deputies, :listed_at, :datetime
  end
end
