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
  has_many :party_memberships, dependent: :delete_all
  has_many :legislature_memberships, dependent: :delete_all
  has_many :candidacies, dependent: :nullify
  has_many :expense_months, dependent: :destroy
  has_many :votes, dependent: :delete_all
  has_many :proposition_authorships, dependent: :destroy
  has_many :propositions, through: :proposition_authorships

  # The API's "situacao" of a deputy who holds a seat now.
  IN_OFFICE = "Exercício".freeze
  TERM_ENDED = "Fim de Mandato".freeze
  # Away for a while, keeping the mandate.
  TEMPORARY_LEAVE = [ "Licença", "Afastado", "Suspenso" ].freeze
  # The API's other values (GET /referencias/deputados/codSituacao), as keys of the tag shown next to a name.
  # A value we don't know gets no tag.
  STATUS_TAGS = {
    "Licença" => :on_leave, "Afastado" => :away, "Suspenso" => :suspended, "Suplência" => :substitute,
    "Convocado" => :called_up, TERM_ENDED => :term_ended, "Vacância" => :vacated
  }.freeze
  # The list of deputies in office is read daily; one not seen on it for this long has left it.
  LISTED_WITHIN = 12.hours

  validates :external_id, presence: true, uniqueness: true
  validates :name, presence: true

  scope :alphabetical, -> { order(:name) }
  scope :search_import, -> { includes(:party, :state) }
  scope :in_office, -> { where(situation: IN_OFFICE) }
  # In office, or on temporary leave from the current legislature (the API keeps some who left long ago as on
  # leave): the deputies whose figures can still change, so who recurring jobs cover.
  scope :active, lambda {
    in_office.or(where(situation: TEMPORARY_LEAVE, legislature_id: Legislature.current&.id || -1))
  }
  scope :not_active, -> { where.not(id: active.select(:id)) }
  scope :with_open_office_period, -> { where(id: OfficePeriod.where(ended_on: nil).select(:deputy_id)) }
  scope :with_photo, -> { where.not(photo_url: [ nil, "" ]) }

  # Photo URLs of `count` random deputies of the current legislature in office that have one (the home page
  # backdrop). Some from old legislatures are still "Exercício" in the API, hence the legislature.
  def self.random_photo_urls(count)
    seated = in_office.where(legislature_id: Legislature.current&.id || -1)
    shown = seated.with_photo.where(photo_available: [ nil, true ])
    urls = shown.order(Arel.sql("RANDOM()")).limit(count).pluck(:photo_url)
    urls.filter_map { |url| HttpUrl.sanitize(url) }
  end

  # The photo to show: none if we know there is nothing at its address (nil means not checked yet).
  def shown_photo_url
    photo_url.presence unless photo_available == false
  end

  # Leaves updated_at (the sitemap's lastmod) alone.
  def record_photo_availability(available)
    update_columns(photo_available: available)
  end

  # Queues an index update for rows written with upsert_all. No-op when Searchkick
  # callbacks are off (the test suite turns them off except in search specs).
  def self.reindex_records(external_ids)
    return unless Searchkick.callbacks?

    where(external_id: external_ids).reindex(mode: :async)
  end

  REFRESH_AFTER = 7.days

  # Recurring refreshes are for active deputies only. Details are refreshed weekly; the list is refreshed daily.
  # Someone marked as in office who is no longer on the list is refreshed at once: their details say where they
  # went. Anyone else is only fetched if their details never were.
  def self.needing_details(older_than: 7.days)
    where(details_fetched_at: nil)
      .or(active.where(details_fetched_at: ...older_than.ago))
      .or(in_office.where(listed_at: nil))
      .or(in_office.where(listed_at: ...LISTED_WITHIN.ago))
      .or(where(id: left_behind_on_leave))
  end

  # On leave when last read, in a legislature that has ended since: read once more, to learn how it ended.
  def self.left_behind_on_leave
    where(situation: TEMPORARY_LEAVE).joins(:legislature)
      .where(legislatures: { ends_on: ...Date.current })
      .where("deputies.details_fetched_at::date <= legislatures.ends_on").select(:id)
  end

  # How long we keep trying to give someone who stopped being active their final refresh.
  FINAL_REFRESH_FOR = 30.days

  # Owed a final refresh, so their end date and last months of spending are recorded (see StatsChain).
  scope :owed_final_refresh, lambda {
    not_active.where(final_refreshed_at: nil, left_at: FINAL_REFRESH_FOR.ago..)
  }

  def active?
    in_office? || (TEMPORARY_LEAVE.include?(situation) && legislature_id.present? &&
                   legislature_id == Legislature.current&.id)
  end

  # Whether they were active when their details were last read (the legislature may have turned since).
  def active_when_read?
    return true if in_office?
    return false unless TEMPORARY_LEAVE.include?(situation) && legislature

    legislature.ends_on >= (details_fetched_at || Time.current).to_date
  end

  def final_refresh_due?
    !active? && final_refreshed_at.nil? && left_at.present? && left_at > FINAL_REFRESH_FOR.ago
  end

  # Alphabetical order as people read it, ignoring case and accents (many older names come in capitals). The
  # database's collation and the index's keywords compare bytes, so both sort on a folded copy of the name;
  # ACCENTED maps to PLAIN one character for one.
  ACCENTED = "áàâãäåçéèêëíìîïñóòôõöúùûüýÿ".freeze
  PLAIN = "aaaaaaceeeeiiiinooooouuuuyy".freeze
  NAME_ORDER = Arel.sql("translate(lower(deputies.name), '#{ACCENTED}', '#{PLAIN}') COLLATE \"C\"")

  # An ORDER BY term: deputies in office before everyone else.
  def self.in_office_first
    Arel.sql(sanitize_sql_array([ "(deputies.situation IS NOT DISTINCT FROM ?) DESC", IN_OFFICE ]))
  end

  # Somebody who left has no stretch in office still running, even while their history does not say so yet: it ends
  # when we saw them leave, or with their last legislature, whichever came first.
  def close_open_office_periods
    return if active?

    legislature_end = legislature.ends_on if legislature && legislature.ends_on < Date.current
    ended = [ left_at&.to_date, legislature_end ].compact.min or return
    office_periods.where(ended_on: nil).find_each do |period|
      period.update!(ended_on: [ ended, period.started_on ].max)
    end
  end

  # --- Presentation / search ------------------------------------------------

  def to_param = "#{id}-#{name.parameterize}"

  def leader? = led_party.present?

  def in_office? = situation == IN_OFFICE

  # Known not to be in office. Some long gone have no "situacao" at all; a deputy whose details have not arrived
  # yet is neither.
  def former? = !in_office? && (situation.present? || details_fetched_at.present?)

  def status_tag = STATUS_TAGS[situation]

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
      in_office: in_office?, # ranks first among equally relevant results
      sort_name: I18n.transliterate(name.to_s).downcase,
      sort_id: id, # the last tie-break, so that pages neither repeat nor skip anyone
      party_id: party_id,
      state_id: state_id,
      search_text: [ name, electoral_name, party&.identifier, state&.abbreviation, state&.name ].compact.uniq.join(" ")
    }
  end
end
