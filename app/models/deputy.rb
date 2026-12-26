# A member of a legislative house, as published by the Câmara dos Deputados
# open-data API (GET /deputados for the list, GET /deputados/{id} for details).
# Written only by background jobs (see DeputyImporter); searched through Elasticsearch (Searchkick).
#
# `kind` says which house: the Câmara API only serves federal deputies, so every
# imported row is "federal" today; "state" is reserved for state assemblies.
class Deputy < ApplicationRecord
  # Index kept fresh asynchronously (Active Job -> Sidekiq); `word_start` fields
  # power autocomplete. `search_text` lets a query mix attributes ("maria PT").
  searchkick callbacks: :async,
             word_start: %i[name electoral_name party_identifier state_abbreviation search_text],
             text_start: %i[name]

  enum :kind, { federal: "federal", state: "state" }, prefix: true, default: "federal"

  belongs_to :party, optional: true
  belongs_to :state, optional: true
  belongs_to :legislature, optional: true
  belongs_to :birth_state, class_name: "State", optional: true
  # The party this deputy currently leads, if any.
  has_one :led_party, class_name: "Party", foreign_key: :leader_id, inverse_of: :leader, dependent: :nullify

  has_many :office_periods, dependent: :destroy
  has_many :legislature_memberships, dependent: :delete_all
  has_many :candidacies, dependent: :nullify
  has_many :expense_months, dependent: :destroy
  has_many :votes, dependent: :delete_all
  has_many :proposition_authorships, dependent: :destroy
  has_many :propositions, through: :proposition_authorships

  # The API's "situacao" of a deputy who holds a seat now. Anything else ("Licença", "Suplência", "Fim de
  # Mandato"...) means they don't: every list of current deputies starts from `in_office`.
  IN_OFFICE = "Exercício".freeze
  # The list of deputies in office is read daily; one not seen on it for this long has left it.
  LISTED_WITHIN = 12.hours

  validates :external_id, presence: true, uniqueness: true
  validates :name, presence: true

  scope :alphabetical, -> { order(:name) }
  scope :search_import, -> { includes(:party, :state) }
  scope :in_office, -> { where(situation: IN_OFFICE) }
  scope :not_in_office, -> { where(situation: nil).or(where.not(situation: IN_OFFICE)) }
  scope :with_photo, -> { where.not(photo_url: [ nil, "" ]) }

  # Photo URLs of `count` random deputies that have one (the home page backdrop).
  def self.random_photo_urls(count)
    urls = in_office.with_photo.order(Arel.sql("RANDOM()")).limit(count).pluck(:photo_url)
    urls.filter_map { |url| HttpUrl.sanitize(url) }
  end

  # Queues an index update for rows written with upsert_all. No-op when Searchkick
  # callbacks are off (the test suite turns them off except in search specs).
  def self.reindex_records(external_ids)
    return unless Searchkick.callbacks?

    where(external_id: external_ids).reindex(mode: :async)
  end

  REFRESH_AFTER = 7.days

  # Recurring refreshes are for deputies in office only. Details are refreshed weekly; the list is refreshed daily.
  # Someone marked as in office who is no longer on the list is refreshed at once: their details say where they
  # went. Anyone else is only fetched if their details never were.
  def self.needing_details(older_than: 7.days)
    where(details_fetched_at: nil)
      .or(in_office.where(details_fetched_at: ...older_than.ago))
      .or(in_office.where(listed_at: nil))
      .or(in_office.where(listed_at: ...LISTED_WITHIN.ago))
  end

  # How long we keep trying to give someone who left their final refresh.
  FINAL_REFRESH_FOR = 30.days

  # Who the daily statistics pass covers: deputies in office, and whoever just left and is still owed a final
  # refresh (so their end date and last months of spending are recorded; see StatsChain).
  def self.in_stats_pass
    in_office.or(where(final_refreshed_at: nil, left_at: FINAL_REFRESH_FOR.ago..)
                   .where.not(situation: IN_OFFICE))
  end

  def final_refresh_due?
    !in_office? && final_refreshed_at.nil? && left_at.present? && left_at > FINAL_REFRESH_FOR.ago
  end

  # --- Presentation / search ------------------------------------------------

  def to_param = "#{id}-#{name.parameterize}"

  def leader? = led_party.present?

  def in_office? = situation == IN_OFFICE

  # Known not to be in office. Some long gone have no "situacao" at all; a deputy whose details have not arrived
  # yet is neither.
  def former? = !in_office? && (situation.present? || details_fetched_at.present?)

  # Only deputies in office are searchable.
  def should_index? = in_office?

  def search_data
    {
      name: name,
      electoral_name: electoral_name,
      civil_name: civil_name,
      party_identifier: party&.identifier,
      party_name: party&.name,
      state_abbreviation: state&.abbreviation,
      state_name: state&.name,
      kind: kind,
      party_id: party_id,
      state_id: state_id,
      search_text: [ name, electoral_name, party&.identifier, state&.abbreviation, state&.name ].compact.uniq.join(" ")
    }
  end
end
