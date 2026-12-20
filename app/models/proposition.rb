# A bill authored or co-authored by deputies (GET /proposicoes). The list endpoint gives no
# status, so `status_*` is filled by one detail call per bill (FetchPropositionStatusJob).
class Proposition < ApplicationRecord
  # The kinds of "project" we count: bills, complementary bills, constitutional amendments,
  # legislative decrees and resolutions. (Excludes requests, opinions, amendments...)
  PROJECT_TYPES = %w[PL PLP PEC PDL PRC].freeze
  # "Transformado em Norma Jurídica": the bill became law (or another binding norm).
  BECAME_LAW = 1140
  STATUS_REFRESH_AFTER = 30.days
  # Bills older than this are not rechecked once their status is known.
  RECHECK_WINDOW = 5.years

  has_many :authorships, class_name: "PropositionAuthorship", dependent: :destroy
  has_many :deputies, through: :authorships

  validates :external_id, :type_code, presence: true

  scope :projects, -> { where(type_code: PROJECT_TYPES) }
  scope :became_law, -> { where(status_code: BECAME_LAW) }
  scope :presented_between, ->(range) { where(presented_on: range) }

  # Bills whose status is unknown, or that haven't become law and are recent enough to still change.
  def self.status_stale
    projects.where(<<~SQL.squish, law: BECAME_LAW, stale: STATUS_REFRESH_AFTER.ago, window: RECHECK_WINDOW.ago.to_date)
      status_fetched_at IS NULL
        OR (status_code IS DISTINCT FROM :law AND status_fetched_at < :stale AND presented_on >= :window)
    SQL
  end

  # The same, minus bills a backfill job is already fetching. Newest first, so recent
  # bills are checked before older ones.
  def self.needing_status
    status_stale.where("status_requested_at IS NULL OR status_requested_at < ?", 1.hour.ago)
                .order(presented_on: :desc, id: :desc)
  end

  def self.claim(propositions) = where(id: propositions.map(&:id)).update_all(status_requested_at: Time.current)
end
