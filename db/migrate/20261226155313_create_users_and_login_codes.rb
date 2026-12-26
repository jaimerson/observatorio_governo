# Accounts. Users hold the little we need; login_codes holds sign-ins and sign-ups waiting for their e-mailed code
# (they are not users, and are purged once expired).
class CreateUsersAndLoginCodes < ActiveRecord::Migration[8.1]
  def change
    create_table :users do |t|
      t.string :name, null: false
      t.string :email, null: false # lowercased
      t.string :google_uid # Google's subject id, for those who signed in with Google
      t.string :token # our own session token, encrypted; nil until the first sign-in
      t.datetime :follows_consented_at
      t.string :follows_consent_version
      t.timestamps
    end
    add_index :users, :email, unique: true
    add_index :users, :google_uid, unique: true

    create_table :login_codes do |t|
      t.string :email, null: false # encrypted
      t.string :name # encrypted; only for sign-ups
      t.boolean :follows_consent, null: false, default: false
      t.string :code_digest # keyed digest; nil until the job sends the code
      t.integer :attempts, null: false, default: 0
      t.datetime :expires_at, null: false
      t.timestamps
    end
    add_index :login_codes, :email, unique: true
    add_index :login_codes, :expires_at
  end
end
