class CreateExpenses < ActiveRecord::Migration[8.1]
  def up
    # The lines behind each month's total, so spending can be listed (GET /deputados/{id}/despesas).
    # The API gives lines no id, so a page of a month is replaced as a whole (see ExpenseImporter).
    # Supplier names are public (the Câmara publishes them with each document); supplier
    # CNPJ/CPF numbers are not kept, since a CPF identifies a private person.
    create_table :expenses do |t|
      t.references :expense_month, null: false, foreign_key: true
      t.integer :page, null: false, limit: 2
      t.string :kind
      t.string :supplier_name
      t.date :issued_on
      t.bigint :document_cents, null: false, default: 0
      t.bigint :disallowed_cents, null: false, default: 0
      t.string :document_url
      t.timestamps
    end
    add_index :expenses, %i[expense_month_id page]

    # Totals now come from the lines. Months fetched before this existed have none: fetch them again.
    remove_column :expense_months, :pages
    execute "UPDATE expense_months SET fetched_at = NULL, requested_at = NULL, total_cents = 0, items_count = 0"
  end

  def down
    drop_table :expenses
    add_column :expense_months, :pages, :jsonb, null: false, default: {}
  end
end
