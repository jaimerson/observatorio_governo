class CreateUserSessions < ActiveRecord::Migration[8.1]
  def change
    create_table :user_sessions do |t|
      t.references :user, null: false, foreign_key: { on_delete: :cascade }
      t.string :token_digest, null: false # SHA-256 of the token in the login cookie
      t.string :device_name # "Firefox · Linux"; nil when not recognised
      t.datetime :expires_at, null: false, index: true
      t.timestamps
    end
  end
end
