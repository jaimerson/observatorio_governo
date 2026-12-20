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
  has_many :expense_months, dependent: :destroy
  has_many :proposition_authorships, dependent: :destroy
  has_many :propositions, through: :proposition_authorships

  validates :external_id, presence: true, uniqueness: true
  validates :name, presence: true

  scope :alphabetical, -> { order(:name) }
  scope :search_import, -> { includes(:party, :state) }
  scope :with_photo, -> { where.not(photo_url: [ nil, "" ]) }

  # Photo URLs of `count` random deputies that have one (the home page backdrop).
  def self.random_photo_urls(count)
    with_photo.order(Arel.sql("RANDOM()")).limit(count).pluck(:photo_url).filter_map { |url| HttpUrl.sanitize(url) }
  end

  # Queues an index update for rows written with upsert_all. No-op when Searchkick
  # callbacks are off (the test suite turns them off except in search specs).
  def self.reindex_records(external_ids)
    return unless Searchkick.callbacks?

    where(external_id: external_ids).reindex(mode: :async)
  end

  # Details are refreshed weekly; the list is refreshed daily.
  def self.needing_details(older_than: 7.days)
    where(details_fetched_at: nil).or(where(details_fetched_at: ...older_than.ago))
  end

  # Stats sources are refreshed weekly. `*_requested_at` keeps the scheduler from queueing the
  # same deputy again while its job is still in flight (an hour is plenty).
  def self.needing_history = needing_refresh(:history)
  def self.needing_propositions = needing_refresh(:propositions)

  def self.needing_refresh(source, older_than: 7.days)
    fetched = arel_table[:"#{source}_fetched_at"]
    requested = arel_table[:"#{source}_requested_at"]
    where(fetched.eq(nil).or(fetched.lt(older_than.ago))).where(requested.eq(nil).or(requested.lt(1.hour.ago)))
  end
  private_class_method :needing_refresh

  # --- Presentation / search ------------------------------------------------

  def to_param = "#{id}-#{name.parameterize}"

  def leader? = led_party.present?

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
