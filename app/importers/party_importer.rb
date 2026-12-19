# Turns GET /partidos and GET /partidos/{id} responses into rows.
class PartyImporter
  # Upserts one page of GET /partidos (the parsed body). Idempotent. Returns the count.
  def self.page(body)
    rows = body.fetch("dados").map { |item| attributes_from_api(item) }
    Party.upsert_all(rows, unique_by: :external_id) if rows.any?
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

  # Applies GET /partidos/{id}: today only the leader. Creates a minimal Deputy for
  # the leader if the deputies list hasn't been imported yet (the deputy fetch fills in
  # the rest later), so job ordering doesn't matter.
  def self.detail(party, body)
    lider = body.dig("dados", "status", "lider")
    party.update!(leader: lider && DeputyImporter.from_party_leader(lider, party: party))
  end
end
