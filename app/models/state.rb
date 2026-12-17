# A Brazilian federative unit (UF), from GET /referencias/uf.
class State < ApplicationRecord
  has_many :deputies, dependent: :nullify

  validates :external_id, presence: true, uniqueness: true
  validates :abbreviation, presence: true, uniqueness: true
  validates :name, presence: true

  scope :alphabetical, -> { order(:name) }

  # Words that stay lowercase in names like "Rio Grande do Norte".
  SMALL_WORDS = %w[de do da dos das].freeze

  def self.import_all(body)
    rows = body.fetch("dados").map { |item| attributes_from_api(item) }
    upsert_all(rows, unique_by: :external_id) if rows.any?
    rows.size
  end

  def self.attributes_from_api(item)
    {
      external_id: Integer(item.fetch("cod")),
      abbreviation: item.fetch("sigla"),
      name: humanize(item.fetch("nome"))
    }
  end

  # "RIO GRANDE DO NORTE" -> "Rio Grande do Norte"
  def self.humanize(name)
    name.downcase.split.map.with_index do |word, i|
      i.positive? && SMALL_WORDS.include?(word) ? word : word.capitalize
    end.join(" ")
  end
end
