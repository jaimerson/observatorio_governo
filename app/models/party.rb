# A political party, as published by the Câmara dos Deputados open-data API
# (GET /partidos). Rows are written by FetchPartiesJob, never during a request.
class Party < ApplicationRecord
  validates :external_id, presence: true, uniqueness: true
  validates :identifier, :name, presence: true

  # Upserts one page of GET /partidos (the parsed body). Idempotent.
  def self.import_page(body)
    rows = body.fetch("dados").map { |item| attributes_from_api(item) }
    upsert_all(rows, unique_by: :external_id) if rows.any?
    rows.size
  end

  # Maps one item of the API's "dados" array to our column names.
  def self.attributes_from_api(item)
    {
      external_id: item.fetch("id"),
      identifier: item.fetch("sigla"),
      name: item.fetch("nome"),
      uri: item["uri"]
    }
  end
end
