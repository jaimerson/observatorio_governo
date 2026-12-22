class AddSupplierTaxIdToExpenses < ActiveRecord::Migration[8.1]
  def change
    add_column :expenses, :supplier_tax_id, :string
  end
end
