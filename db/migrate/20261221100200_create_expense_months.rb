class CreateExpenseMonths < ActiveRecord::Migration[8.1]
  def change
    # Quota (cota parlamentar) spending of one deputy in one month, summed from
    # GET /deputados/{id}/despesas. Only totals are kept: no suppliers, documents or
    # amounts per line. `pages` holds each fetched page's sum, so a page job can be
    # repeated without double counting; fetched_at is set when the last page arrived.
    create_table :expense_months do |t|
      t.references :deputy, null: false, foreign_key: true
      t.integer :year, null: false, limit: 2
      t.integer :month, null: false, limit: 2
      t.bigint :total_cents, null: false, default: 0
      t.integer :items_count, null: false, default: 0
      t.jsonb :pages, null: false, default: {}
      t.datetime :requested_at
      t.datetime :fetched_at
      t.timestamps
    end
    add_index :expense_months, %i[deputy_id year month], unique: true
  end
end
