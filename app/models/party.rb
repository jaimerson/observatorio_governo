# A political party, as published by the Câmara dos Deputados open-data API
# (GET /partidos). Rows are written by FetchPartiesJob, never during a request.
class Party < ApplicationRecord
  validates :camara_id, presence: true, uniqueness: true
  validates :acronym, :name, presence: true

  # Maps one item of the API's "dados" array to our column names.
  def self.attributes_from_api(item)
    {
      camara_id: item.fetch("id"),
      acronym: item.fetch("sigla"),
      name: item.fetch("nome"),
      uri: item["uri"]
    }
  end
end
