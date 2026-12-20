# A legislature (a four-year term of the Câmara), from GET /legislaturas.
class Legislature < ApplicationRecord
  has_many :deputies, dependent: :nullify

  validates :external_id, presence: true, uniqueness: true
  validates :starts_on, :ends_on, presence: true

  scope :latest_first, -> { order(external_id: :desc) }

  # The legislature in session on `today` (the newest one if none is, e.g. during the recess).
  def self.current(today = Date.current)
    find_by("starts_on <= ? AND ends_on >= ?", today, today) || latest_first.first
  end

  def period = starts_on..ends_on
end
