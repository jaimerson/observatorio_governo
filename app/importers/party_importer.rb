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

  # Applies GET /partidos/{id}: the counts, the electoral number and the leader. Creates a minimal Deputy for
  # the leader if the deputies list hasn't been imported yet (the deputy fetch fills in
  # the rest later), so job ordering doesn't matter.
  def self.detail(party, body)
    data = body.fetch("dados")
    status = data["status"] || {}
    lider = status["lider"]
    party.update!(leader: lider && DeputyImporter.from_party_leader(lider, party: party),
                  electoral_number: count(data["numeroEleitoral"]),
                  members_count: count(status["totalMembros"]), sworn_in_count: count(status["totalPosse"]))
  end

  # One page of GET /partidos/{id}/membros for a legislature, asked under the party's id `source_id`. The last page
  # marks the list as fetched. Idempotent.
  def self.members(party, source_id, legislature, body)
    rows = body.fetch("dados").filter_map do |item|
      id = item["id"] or next
      { party_id: party.id, legislature_number: legislature, deputy_external_id: id }
    end
    PartyLegislatureMember.insert_all(rows, unique_by: %i[party_id legislature_number deputy_external_id]) if rows.any?
    return if Camara::Client.next_page?(body)

    PartyMemberFetch.upsert({ party_id: party.id, source_external_id: source_id, legislature_number: legislature,
                              fetched_at: Time.current },
                            unique_by: %i[party_id source_external_id legislature_number])
  end

  # The API sends numbers as strings, or null.
  def self.count(value) = Integer(value.to_s, 10, exception: false)
  private_class_method :count
end
