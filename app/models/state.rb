# A Brazilian federative unit (UF), from GET /referencias/uf.
class State < ApplicationRecord
  has_many :deputies, dependent: :nullify

  validates :external_id, presence: true, uniqueness: true
  validates :abbreviation, presence: true, uniqueness: true
  validates :name, presence: true

  scope :alphabetical, -> { order(:name) }

  def to_param = abbreviation.downcase
end
