# Turns GET /referencias/uf into rows.
class StateImporter
  # Words that stay lowercase in names like "Rio Grande do Norte".
  SMALL_WORDS = %w[de do da dos das].freeze

  # Upserts the whole (unpaginated) response. Idempotent. Returns the count.
  def self.all(body)
    rows = body.fetch("dados").map { |item| attributes_from_api(item) }
    State.upsert_all(rows, unique_by: :external_id) if rows.any?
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
