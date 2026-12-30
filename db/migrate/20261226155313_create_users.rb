# Accounts: only the little we need. google_uid is nullable so that Google need not stay the only way to sign in.
class CreateUsers < ActiveRecord::Migration[8.1]
  def change
    create_table :users do |t|
      t.string :name, null: false
      t.string :email, null: false # lowercased
      t.string :google_uid # Google's subject id
      t.string :token # our own session token, encrypted; nil until the first sign-in
      t.datetime :follows_consented_at
      t.string :follows_consent_version
      t.timestamps
    end
    add_index :users, :email, unique: true
    add_index :users, :google_uid, unique: true
  end
end
