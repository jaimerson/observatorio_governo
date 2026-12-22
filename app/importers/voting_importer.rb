# Turns the Câmara's voting endpoints into rows. Written only by background jobs and rake tasks.
class VotingImporter
  # One page of GET /votacoes. Idempotent (a voting is one row by its API id); what we already know
  # about a voting (its votes, its bills) is left alone. Returns the ids of the votings on the page.
  def self.listing(body)
    rows = body.fetch("dados").filter_map { |item| attributes_from_api(item) }
    return [] if rows.empty?

    Voting.upsert_all(rows.uniq { |row| row[:external_id] }, unique_by: :external_id)
    rows.pluck(:external_id)
  end

  # GET /votacoes/{id}/votos. Keeps the votes of the deputies we have. Returns how many votes the voting has
  # (nominal votings only; the rest answer with none).
  def self.votes(voting, body)
    items = body.fetch("dados")
    deputy_ids = Deputy.where(external_id: items.filter_map { |item|
 item.dig("deputado_", "id") }).pluck(:external_id, :id).to_h
    rows = items.filter_map do |item|
      deputy_id = deputy_ids[item.dig("deputado_", "id")]
      next unless deputy_id && item["tipoVoto"].present?

      { voting_id: voting.id, deputy_id: deputy_id, choice: item["tipoVoto"].to_s.strip.first(40),
        party_code: item.dig("deputado_", "siglaPartido").to_s.strip.first(20).presence,
        registered_at: parse_time(item["dataRegistroVoto"]) }
    end
    Vote.upsert_all(rows.uniq { |row| row[:deputy_id] }, unique_by: %i[voting_id deputy_id]) if rows.any?
    voting.update_columns(votes_fetched_at: Time.current, votes_failed_at: nil)
    items.size
  end

  # GET /votacoes/{id}: links the voting to the bills it was about. A bill that is not in our database yet
  # is added (only the facts the API gives about it); one that is (say, a bill a deputy authored) is
  # left untouched and simply linked, so no bill is ever stored twice.
  def self.detail(voting, body)
    bills = Array(body.dig("dados", "proposicoesAfetadas")).filter_map do |item|
      PropositionImporter.attributes_from_api(item) if item["id"] && item["siglaTipo"].present?
    end
    if bills.any?
      Proposition.insert_all(bills.uniq { |bill| bill[:external_id] }, unique_by: :external_id)
      ids = Proposition.where(external_id: bills.pluck(:external_id)).pluck(:id)
      VotingProposition.insert_all(ids.map { |id| { voting_id: voting.id, proposition_id: id } },
                                   unique_by: %i[voting_id proposition_id])
    end
    voting.update_columns(detail_fetched_at: Time.current)
    bills.size
  end

  def self.attributes_from_api(item)
    registered = parse_time(item["dataHoraRegistro"]) || return
    {
      external_id: item.fetch("id"),
      voted_on: parse_date(item["data"]) || registered.to_date,
      registered_at: registered,
      body_code: item["siglaOrgao"],
      description: item["descricao"],
      approved: item["aprovacao"].nil? ? nil : item["aprovacao"].to_i == 1
    }
  end

  def self.parse_time(value)
    Time.zone.parse(value.to_s.presence || "")
  rescue ArgumentError
    nil
  end

  def self.parse_date(value)
    Date.iso8601(value.to_s[0, 10])
  rescue Date::Error
    nil
  end
  private_class_method :parse_time, :parse_date
end
