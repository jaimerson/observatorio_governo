# A legislature (a four-year term of the Câmara), from GET /legislaturas.
class Legislature < ApplicationRecord
  has_many :deputies, dependent: :nullify
  has_many :memberships, class_name: "LegislatureMembership", dependent: :delete_all

  validates :external_id, presence: true, uniqueness: true
  validates :starts_on, :ends_on, presence: true

  scope :latest_first, -> { order(external_id: :desc) }

  # The legislature in session on `today` (the newest one if none is, e.g. during the recess).
  def self.current(today = Date.current)
    find_by("starts_on <= ? AND ends_on >= ?", today, today) || latest_first.first
  end

  # The API id of the legislature in session on `date` (they run from 1 February to 31 January), or nil.
  def self.external_id_on(date) = where("starts_on <= ? AND ends_on >= ?", date, date).pick(:external_id)

  def period = starts_on..ends_on
end
