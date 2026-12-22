class CreateOfficePeriods < ActiveRecord::Migration[8.1]
  def change
    # Stretches in which a deputy was actually exercising the mandate (from
    # GET /deputados/{id}/historico). An open period has no ended_on.
    create_table :office_periods do |t|
      t.references :deputy, null: false, foreign_key: true
      t.date :started_on, null: false
      t.date :ended_on
      t.timestamps
    end
  end
end
