# A legislature (a four-year term of the Câmara), from GET /legislaturas.
class Legislature < ApplicationRecord
  has_many :deputies, dependent: :nullify

  validates :external_id, presence: true, uniqueness: true
  validates :starts_on, :ends_on, presence: true

  scope :latest_first, -> { order(external_id: :desc) }
end
