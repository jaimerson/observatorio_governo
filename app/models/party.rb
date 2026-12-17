# A political party, as published by the Câmara dos Deputados open-data API
# (GET /partidos). Rows are written by FetchPartiesJob, never during a request.
class Party < ApplicationRecord
  has_many :deputies, dependent: :nullify
  # The party's current leader in the Câmara, set by FetchPartyDetailJob.
  belongs_to :leader, class_name: "Deputy", optional: true

  validates :external_id, presence: true, uniqueness: true
  validates :identifier, :name, presence: true

  # Upserts one page of GET /partidos (the parsed body). Idempotent.
  def self.import_page(body)
    rows = body.fetch("dados").map { |item| attributes_from_api(item) }
    upsert_all(rows, unique_by: :external_id) if rows.any?
    rows.size
  end

  # Applies GET /partidos/{id}: today only the leader. Creates a minimal Deputy
  # for the leader if the deputies list hasn't been imported yet (the deputy
  # fetch fills in the rest later), so job ordering doesn't matter.
  def import_detail(body)
    lider = body.dig("dados", "status", "lider")
    update!(leader: lider && Deputy.find_or_create_from_leader(lider, party: self))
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
