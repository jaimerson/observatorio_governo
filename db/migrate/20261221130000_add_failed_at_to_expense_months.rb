class AddFailedAtToExpenseMonths < ActiveRecord::Migration[8.1]
  def change
    add_column :expense_months, :failed_at, :datetime
  end
end
