class AddSeatedToParties < ActiveRecord::Migration[8.1]
  def change
    # Whether the party is on the Câmara's current list. The ones we have so far all came from it.
    add_column :parties, :seated, :boolean, default: false, null: false
    up_only { execute "UPDATE parties SET seated = TRUE" }
  end
end
