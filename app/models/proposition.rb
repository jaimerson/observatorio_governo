# A bill authored or co-authored by deputies (GET /proposicoes). The list endpoint gives no
# status, so `status_*` is filled by one detail call per bill (FetchPropositionStatusJob).
class Proposition < ApplicationRecord
  # The kinds of "project" we count: bills, complementary bills, constitutional amendments,
  # legislative decrees and resolutions. (Excludes requests, opinions, amendments...)
  PROJECT_TYPES = %w[PL PLP PEC PDL PRC].freeze
  # "Transformado em Norma Jurídica": the bill became law (or another binding norm).
  BECAME_LAW = 1140
  # "Aguardando Apreciação pelo Senado Federal": the Câmara approved it and sent it on.
  AWAITING_SENATE = 926
  # What counts as "approved": passed by the Câmara (and, for the first, the whole way).
  APPROVED = [ BECAME_LAW, AWAITING_SENATE ].freeze
  # Statuses a bill does not move on from: law, archived, vetoed, rejected, withdrawn, turned into another bill,
  # finished, lapsed. (One that does move after all is caught by the daily check of movements.)
  CLOSED = [ BECAME_LAW, 923, 930, 937, 941, 950, 1230, 1285, 1292, 1384 ].freeze
  STATUS_REFRESH_AFTER = 30.days
  # Bills older than this are not rechecked once their status is known.
  RECHECK_WINDOW = 5.years

  has_many :authorships, class_name: "PropositionAuthorship", dependent: :destroy
  has_many :deputies, through: :authorships
  has_many :voting_propositions, dependent: :delete_all
  has_many :votings, through: :voting_propositions

  validates :external_id, :type_code, presence: true

  # Bills are addressed by the API's id in URLs.
  def to_param = external_id.to_s

  # Voted on by name.
  scope :voted, lambda {
    where("EXISTS (SELECT 1 FROM voting_propositions vp WHERE vp.proposition_id = propositions.id)")
  }
  # Voted on, authors never read, and not asked for in the last day.
  scope :authors_due, lambda {
    voted.where(authors_fetched_at: nil)
         .where("authors_requested_at IS NULL OR authors_requested_at < ?", 1.day.ago)
  }
  scope :open_status, -> { where(status_code: nil).or(where.not(status_code: CLOSED)) }
  scope :recheck_due, -> { where(status_recheck_at: ..Time.current) }
  scope :projects, -> { where(type_code: PROJECT_TYPES) }
  scope :became_law, -> { where(status_code: BECAME_LAW) }
  scope :awaiting_senate, -> { where(status_code: AWAITING_SENATE) }
  scope :approved, -> { where(status_code: APPROVED) }
  scope :presented_between, ->(range) { where(presented_on: range) }

  # Bills whose status is unknown, or that haven't become law and are recent enough to still change.
  # The bill's page on the Câmara's site (its "ficha de tramitação"), built from our id, never from API text.
  def camara_url = "https://www.camara.leg.br/proposicoesWeb/fichadetramitacao?idProposicao=#{Integer(external_id)}"

  def self.status_stale
    projects.where(<<~SQL.squish, law: BECAME_LAW, stale: STATUS_REFRESH_AFTER.ago, window: RECHECK_WINDOW.ago.to_date)
      status_fetched_at IS NULL
        OR (status_code IS DISTINCT FROM :law AND status_fetched_at < :stale AND presented_on >= :window)
    SQL
  end
end
