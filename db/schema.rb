# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_18_110000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "deputies", force: :cascade do |t|
    t.integer "external_id", null: false
    t.string "kind", default: "federal", null: false
    t.string "name", null: false
    t.string "email"
    t.string "photo_url"
    t.string "uri"
    t.bigint "party_id"
    t.bigint "state_id"
    t.bigint "legislature_id"
    t.string "electoral_name"
    t.string "civil_name"
    t.string "situation"
    t.string "electoral_condition"
    t.string "sex", limit: 1
    t.date "birth_date"
    t.date "died_on"
    t.string "birth_city"
    t.bigint "birth_state_id"
    t.string "education"
    t.string "website_url"
    t.jsonb "social_urls", default: [], null: false
    t.string "office_building"
    t.string "office_room"
    t.string "office_floor"
    t.string "office_phone"
    t.string "office_email"
    t.datetime "details_fetched_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "cpf", limit: 11
    t.index ["birth_state_id"], name: "index_deputies_on_birth_state_id"
    t.index ["cpf"], name: "index_deputies_on_cpf"
    t.index ["external_id"], name: "index_deputies_on_external_id", unique: true
    t.index ["kind"], name: "index_deputies_on_kind"
    t.index ["legislature_id"], name: "index_deputies_on_legislature_id"
    t.index ["name"], name: "index_deputies_on_name"
    t.index ["party_id"], name: "index_deputies_on_party_id"
    t.index ["state_id"], name: "index_deputies_on_state_id"
  end

  create_table "legislatures", force: :cascade do |t|
    t.integer "external_id", null: false
    t.date "starts_on", null: false
    t.date "ends_on", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["external_id"], name: "index_legislatures_on_external_id", unique: true
  end

  create_table "parties", force: :cascade do |t|
    t.integer "external_id", null: false
    t.string "identifier", null: false
    t.string "name", null: false
    t.string "uri"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "leader_id"
    t.index ["external_id"], name: "index_parties_on_external_id", unique: true
    t.index ["leader_id"], name: "index_parties_on_leader_id"
  end

  create_table "states", force: :cascade do |t|
    t.integer "external_id", null: false
    t.string "abbreviation", null: false
    t.string "name", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["abbreviation"], name: "index_states_on_abbreviation", unique: true
    t.index ["external_id"], name: "index_states_on_external_id", unique: true
  end

  add_foreign_key "deputies", "legislatures", on_delete: :nullify
  add_foreign_key "deputies", "parties", on_delete: :nullify
  add_foreign_key "deputies", "states", column: "birth_state_id", on_delete: :nullify
  add_foreign_key "deputies", "states", on_delete: :nullify
  add_foreign_key "parties", "deputies", column: "leader_id", on_delete: :nullify
end
