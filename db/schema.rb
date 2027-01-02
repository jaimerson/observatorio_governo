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

ActiveRecord::Schema[8.1].define(version: 2027_01_02_160428) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "candidacies", force: :cascade do |t|
    t.integer "election_year", limit: 2, null: false
    t.bigint "sequential", null: false
    t.bigint "deputy_id"
    t.string "cpf", limit: 11
    t.string "name", null: false
    t.string "ballot_name"
    t.integer "ballot_number"
    t.integer "office_code", limit: 2
    t.string "office"
    t.string "state_abbreviation", limit: 2, null: false
    t.string "electoral_unit_code"
    t.string "electoral_unit_name"
    t.integer "party_number", limit: 2
    t.string "party_identifier"
    t.string "party_name"
    t.string "situation"
    t.string "result"
    t.integer "round", limit: 2, default: 1, null: false
    t.bigint "assets_total_cents"
    t.integer "assets_count", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["cpf"], name: "index_candidacies_on_cpf"
    t.index ["deputy_id"], name: "index_candidacies_on_deputy_id"
    t.index ["election_year", "office_code"], name: "index_candidacies_on_election_year_and_office_code"
    t.index ["election_year", "state_abbreviation", "sequential"], name: "idx_on_election_year_state_abbreviation_sequential_4798f85672", unique: true
  end

  create_table "data_migrations", primary_key: "version", id: :string, force: :cascade do |t|
    t.datetime "ran_at", null: false
  end

  create_table "declared_assets", force: :cascade do |t|
    t.bigint "candidacy_id", null: false
    t.integer "order_number", null: false
    t.integer "type_code", limit: 2
    t.string "type_name"
    t.text "description"
    t.bigint "value_cents", default: 0, null: false
    t.datetime "imported_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["candidacy_id", "order_number"], name: "index_declared_assets_on_candidacy_id_and_order_number", unique: true
  end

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
    t.datetime "history_fetched_at"
    t.datetime "propositions_fetched_at"
    t.datetime "backfill_requested_at"
    t.datetime "backfill_completed_at"
    t.datetime "listed_at"
    t.datetime "left_at"
    t.datetime "final_refreshed_at"
    t.integer "backfill_failures", default: 0, null: false
    t.boolean "photo_available"
    t.index ["birth_state_id"], name: "index_deputies_on_birth_state_id"
    t.index ["cpf"], name: "index_deputies_on_cpf"
    t.index ["external_id"], name: "index_deputies_on_external_id", unique: true
    t.index ["kind"], name: "index_deputies_on_kind"
    t.index ["legislature_id"], name: "index_deputies_on_legislature_id"
    t.index ["name"], name: "index_deputies_on_name"
    t.index ["party_id"], name: "index_deputies_on_party_id"
    t.index ["situation"], name: "index_deputies_on_situation"
    t.index ["state_id"], name: "index_deputies_on_state_id"
  end

  create_table "election_files", force: :cascade do |t|
    t.integer "election_year", limit: 2, null: false
    t.integer "kind", limit: 2, null: false
    t.string "url", null: false
    t.datetime "remote_modified_at"
    t.datetime "started_at"
    t.datetime "imported_at"
    t.datetime "failed_at"
    t.integer "rows_count"
    t.boolean "pending", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["election_year", "kind"], name: "index_election_files_on_election_year_and_kind", unique: true
  end

  create_table "expense_months", force: :cascade do |t|
    t.bigint "deputy_id", null: false
    t.integer "year", limit: 2, null: false
    t.integer "month", limit: 2, null: false
    t.bigint "total_cents", default: 0, null: false
    t.integer "items_count", default: 0, null: false
    t.datetime "fetched_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "failed_at"
    t.integer "failures", default: 0, null: false
    t.index ["deputy_id", "year", "month"], name: "index_expense_months_on_deputy_id_and_year_and_month", unique: true
    t.index ["deputy_id"], name: "index_expense_months_on_deputy_id"
  end

  create_table "expenses", force: :cascade do |t|
    t.bigint "expense_month_id", null: false
    t.integer "page", limit: 2, null: false
    t.string "kind"
    t.string "supplier_name"
    t.date "issued_on"
    t.bigint "document_cents", default: 0, null: false
    t.bigint "disallowed_cents", default: 0, null: false
    t.string "document_url"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "supplier_tax_id"
    t.index ["expense_month_id", "page"], name: "index_expenses_on_expense_month_id_and_page"
    t.index ["expense_month_id"], name: "index_expenses_on_expense_month_id"
  end

  create_table "feed_items", force: :cascade do |t|
    t.string "kind", null: false
    t.bigint "subject_id", null: false
    t.datetime "occurred_at", null: false
    t.bigint "deputy_ids", default: [], null: false, array: true
    t.bigint "party_ids", default: [], null: false, array: true
    t.bigint "state_ids", default: [], null: false, array: true
    t.index ["deputy_ids"], name: "index_feed_items_on_deputy_ids", using: :gin
    t.index ["kind", "occurred_at", "id"], name: "index_feed_items_on_kind_and_occurred_at_and_id"
    t.index ["kind", "subject_id"], name: "index_feed_items_on_kind_and_subject_id", unique: true
    t.index ["occurred_at", "id"], name: "index_feed_items_on_occurred_at_and_id"
    t.index ["party_ids"], name: "index_feed_items_on_party_ids", using: :gin
    t.index ["state_ids"], name: "index_feed_items_on_state_ids", using: :gin
  end

  create_table "follows", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "deputy_id"
    t.bigint "party_id"
    t.bigint "state_id"
    t.datetime "created_at", null: false
    t.index ["deputy_id"], name: "index_follows_on_deputy_id"
    t.index ["party_id"], name: "index_follows_on_party_id"
    t.index ["state_id"], name: "index_follows_on_state_id"
    t.index ["user_id", "deputy_id"], name: "index_follows_on_user_id_and_deputy_id", unique: true, where: "(deputy_id IS NOT NULL)"
    t.index ["user_id", "party_id"], name: "index_follows_on_user_id_and_party_id", unique: true, where: "(party_id IS NOT NULL)"
    t.index ["user_id", "state_id"], name: "index_follows_on_user_id_and_state_id", unique: true, where: "(state_id IS NOT NULL)"
    t.check_constraint "num_nonnulls(deputy_id, party_id, state_id) = 1", name: "follows_one_target"
  end

  create_table "legislature_memberships", force: :cascade do |t|
    t.bigint "deputy_id", null: false
    t.bigint "legislature_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["deputy_id", "legislature_id"], name: "index_legislature_memberships_on_deputy_id_and_legislature_id", unique: true
    t.index ["deputy_id"], name: "index_legislature_memberships_on_deputy_id"
    t.index ["legislature_id"], name: "index_legislature_memberships_on_legislature_id"
  end

  create_table "legislatures", force: :cascade do |t|
    t.integer "external_id", null: false
    t.date "starts_on", null: false
    t.date "ends_on", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "members_fetched_at"
    t.index ["external_id"], name: "index_legislatures_on_external_id", unique: true
  end

  create_table "news_articles", force: :cascade do |t|
    t.string "source_key", null: false
    t.string "url", null: false
    t.string "title", null: false
    t.text "description"
    t.datetime "published_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "headline_only", default: false, null: false
    t.text "full_text"
    t.string "image_url"
    t.string "image_credit"
    t.index ["published_at"], name: "index_news_articles_on_published_at"
    t.index ["source_key", "published_at"], name: "index_news_articles_on_source_key_and_published_at"
    t.index ["url"], name: "index_news_articles_on_url", unique: true
  end

  create_table "news_feeds", force: :cascade do |t|
    t.string "source_key", null: false
    t.string "etag"
    t.string "last_modified"
    t.datetime "requested_at"
    t.datetime "fetched_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["source_key"], name: "index_news_feeds_on_source_key", unique: true
  end

  create_table "office_periods", force: :cascade do |t|
    t.bigint "deputy_id", null: false
    t.date "started_on", null: false
    t.date "ended_on"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["deputy_id"], name: "index_office_periods_on_deputy_id"
  end

  create_table "parties", force: :cascade do |t|
    t.integer "external_id", null: false
    t.string "identifier", null: false
    t.string "name", null: false
    t.string "uri"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "leader_id"
    t.boolean "seated", default: false, null: false
    t.integer "electoral_number"
    t.integer "members_count"
    t.integer "sworn_in_count"
    t.index ["external_id"], name: "index_parties_on_external_id", unique: true
    t.index ["leader_id"], name: "index_parties_on_leader_id"
  end

  create_table "party_legislature_members", force: :cascade do |t|
    t.bigint "party_id", null: false
    t.integer "legislature_number", null: false
    t.integer "deputy_external_id", null: false
    t.index ["party_id", "legislature_number", "deputy_external_id"], name: "idx_on_party_id_legislature_number_deputy_external__b566fd0ecc", unique: true
  end

  create_table "party_member_fetches", force: :cascade do |t|
    t.bigint "party_id", null: false
    t.integer "source_external_id", null: false
    t.integer "legislature_number", null: false
    t.datetime "fetched_at", null: false
    t.index ["party_id", "source_external_id", "legislature_number"], name: "idx_on_party_id_source_external_id_legislature_numb_cf19ab60ea", unique: true
  end

  create_table "party_memberships", force: :cascade do |t|
    t.bigint "deputy_id", null: false
    t.string "party_identifier", null: false
    t.integer "party_external_id"
    t.date "started_on", null: false
    t.date "ended_on", null: false
    t.index ["deputy_id", "started_on"], name: "index_party_memberships_on_deputy_id_and_started_on", unique: true
    t.index ["party_identifier"], name: "index_party_memberships_on_party_identifier"
  end

  create_table "proposition_authorships", force: :cascade do |t|
    t.bigint "deputy_id", null: false
    t.bigint "proposition_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["deputy_id", "proposition_id"], name: "index_proposition_authorships_on_deputy_id_and_proposition_id", unique: true
    t.index ["deputy_id"], name: "index_proposition_authorships_on_deputy_id"
    t.index ["proposition_id"], name: "index_proposition_authorships_on_proposition_id"
  end

  create_table "propositions", force: :cascade do |t|
    t.integer "external_id", null: false
    t.string "type_code", null: false
    t.integer "number"
    t.integer "year"
    t.date "presented_on"
    t.text "summary"
    t.integer "status_code"
    t.string "status_description"
    t.datetime "status_fetched_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "full_text_url"
    t.datetime "authors_fetched_at"
    t.datetime "authors_requested_at"
    t.datetime "presented_at"
    t.datetime "presented_at_requested_at"
    t.index ["external_id"], name: "index_propositions_on_external_id", unique: true
    t.index ["id"], name: "index_propositions_without_presented_at", where: "(presented_at IS NULL)"
    t.index ["presented_on"], name: "index_propositions_on_presented_on"
    t.index ["status_code"], name: "index_propositions_on_status_code"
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

  create_table "unknown_deputies", force: :cascade do |t|
    t.bigint "external_id", null: false
    t.bigint "legislature_ids", default: [], null: false, array: true
    t.bigint "proposition_ids", default: [], null: false, array: true
    t.datetime "requested_at"
    t.datetime "failed_at"
    t.datetime "resolved_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "failures", default: 0, null: false
    t.index ["external_id"], name: "index_unknown_deputies_on_external_id", unique: true
    t.index ["requested_at"], name: "index_unknown_deputies_on_requested_at", where: "(resolved_at IS NULL)"
  end

  create_table "user_sessions", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "token_digest", null: false
    t.string "device_name"
    t.datetime "expires_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["expires_at"], name: "index_user_sessions_on_expires_at"
    t.index ["user_id"], name: "index_user_sessions_on_user_id"
  end

  create_table "users", force: :cascade do |t|
    t.string "name", null: false
    t.string "email", null: false
    t.string "google_uid"
    t.datetime "follows_consented_at"
    t.string "follows_consent_version"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["google_uid"], name: "index_users_on_google_uid", unique: true
  end

  create_table "votes", force: :cascade do |t|
    t.bigint "voting_id", null: false
    t.bigint "deputy_id", null: false
    t.string "choice", null: false
    t.string "party_code"
    t.datetime "registered_at"
    t.index ["deputy_id", "voting_id"], name: "index_votes_on_deputy_id_and_voting_id"
    t.index ["voting_id", "deputy_id"], name: "index_votes_on_voting_id_and_deputy_id", unique: true
  end

  create_table "voting_months", force: :cascade do |t|
    t.integer "year", limit: 2, null: false
    t.integer "month", limit: 2, null: false
    t.datetime "requested_at"
    t.datetime "listed_at"
    t.datetime "completed_at"
    t.datetime "failed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["year", "month"], name: "index_voting_months_on_year_and_month", unique: true
  end

  create_table "voting_propositions", force: :cascade do |t|
    t.bigint "voting_id", null: false
    t.bigint "proposition_id", null: false
    t.index ["proposition_id"], name: "index_voting_propositions_on_proposition_id"
    t.index ["voting_id", "proposition_id"], name: "index_voting_propositions_on_voting_id_and_proposition_id", unique: true
    t.index ["voting_id"], name: "index_voting_propositions_on_voting_id"
  end

  create_table "votings", force: :cascade do |t|
    t.string "external_id", null: false
    t.date "voted_on", null: false
    t.datetime "registered_at", null: false
    t.string "body_code"
    t.text "description"
    t.boolean "approved"
    t.datetime "votes_fetched_at"
    t.datetime "votes_failed_at"
    t.integer "votes_total"
    t.datetime "detail_fetched_at"
    t.datetime "detail_failed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "votes_missing", array: true
    t.index ["external_id"], name: "index_votings_on_external_id", unique: true
    t.index ["id"], name: "index_votings_with_missing_voters", where: "(cardinality(votes_missing) > 0)"
    t.index ["registered_at"], name: "index_votings_with_voters_unrecorded", where: "((votes_missing IS NULL) AND (votes_total IS NOT NULL))"
    t.index ["voted_on", "id"], name: "index_votings_on_voted_on_and_id"
    t.index ["votes_fetched_at"], name: "index_votings_pending_votes", where: "(votes_fetched_at IS NULL)"
  end

  add_foreign_key "candidacies", "deputies", on_delete: :nullify
  add_foreign_key "declared_assets", "candidacies", on_delete: :cascade
  add_foreign_key "deputies", "legislatures", on_delete: :nullify
  add_foreign_key "deputies", "parties", on_delete: :nullify
  add_foreign_key "deputies", "states", column: "birth_state_id", on_delete: :nullify
  add_foreign_key "deputies", "states", on_delete: :nullify
  add_foreign_key "expense_months", "deputies"
  add_foreign_key "expenses", "expense_months"
  add_foreign_key "follows", "deputies", on_delete: :cascade
  add_foreign_key "follows", "parties", on_delete: :cascade
  add_foreign_key "follows", "states", on_delete: :cascade
  add_foreign_key "follows", "users", on_delete: :cascade
  add_foreign_key "legislature_memberships", "deputies"
  add_foreign_key "legislature_memberships", "legislatures"
  add_foreign_key "office_periods", "deputies"
  add_foreign_key "parties", "deputies", column: "leader_id", on_delete: :nullify
  add_foreign_key "party_legislature_members", "parties", on_delete: :cascade
  add_foreign_key "party_member_fetches", "parties", on_delete: :cascade
  add_foreign_key "party_memberships", "deputies", on_delete: :cascade
  add_foreign_key "proposition_authorships", "deputies"
  add_foreign_key "proposition_authorships", "propositions"
  add_foreign_key "user_sessions", "users", on_delete: :cascade
  add_foreign_key "votes", "deputies"
  add_foreign_key "votes", "votings"
  add_foreign_key "voting_propositions", "propositions"
  add_foreign_key "voting_propositions", "votings"
end
