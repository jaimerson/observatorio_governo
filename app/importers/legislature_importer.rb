# Turns GET /legislaturas into rows.
class LegislatureImporter
  # Upserts one page. Idempotent. Returns the count.
  def self.page(body)
    rows = body.fetch("dados").map { |item| attributes_from_api(item) }
    Legislature.upsert_all(rows, unique_by: :external_id) if rows.any?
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
