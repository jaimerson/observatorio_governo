# A legislature (a four-year term of the Câmara), from GET /legislaturas.
class Legislature < ApplicationRecord
  has_many :deputies, dependent: :nullify

  validates :external_id, presence: true, uniqueness: true
  validates :starts_on, :ends_on, presence: true

  scope :latest_first, -> { order(external_id: :desc) }

  def self.import_page(body)
    rows = body.fetch("dados").map { |item| attributes_from_api(item) }
    upsert_all(rows, unique_by: :external_id) if rows.any?
    rows.size
  end

  def self.attributes_from_api(item)
    {
      external_id: item.fetch("id"),
      starts_on: item.fetch("dataInicio"),
      ends_on: item.fetch("dataFim")
    }
  end
end
