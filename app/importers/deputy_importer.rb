# Turns Câmara API responses about deputies into rows. Written only by background
# jobs (and rake tasks); the Deputy model itself stays persistence and search.
class DeputyImporter
  # Upserts one page of GET /deputados (the parsed body), linking party, state and
  # legislature by their API ids. Leaves detail columns untouched. Returns the count.
  def self.page(body)
    parties = Party.pluck(:external_id, :id).to_h
    states = State.pluck(:abbreviation, :id).to_h
    legislatures = Legislature.pluck(:external_id, :id).to_h

    # Without filters the list is exactly who is in office at the time of the request.
    listed = { situation: Deputy::IN_OFFICE }
    rows = body.fetch("dados").map do |item|
      attributes_from_api(item).merge(listed,
        party_id: parties[Camara::Client.id_from_uri(item["uriPartido"])],
        state_id: states[item["siglaUf"]],
        legislature_id: legislatures[item["idLegislatura"]]
      )
    end
    return 0 if rows.empty?

    Deputy.upsert_all(rows, unique_by: :external_id)
    # On its own: in the upsert it would move updated_at (the sitemap's lastmod) every day.
    Deputy.where(external_id: rows.pluck(:external_id)).update_all(listed_at: Time.current)
    Deputy.reindex_records(rows.pluck(:external_id)) # upsert_all skips callbacks
    rows.size
  end

  # Maps one item of GET /deputados to our column names.
  def self.attributes_from_api(item)
    {
      external_id: item.fetch("id"),
      kind: "federal",
      name: item.fetch("nome"),
      email: item["email"],
      photo_url: HttpUrl.sanitize(item["urlFoto"]),
      uri: item["uri"]
    }
  end

  # Applies GET /deputados/{id}, including the CPF the API publishes (public data for
  # public servants). The CPF is never rendered, never part of `search_data`, and
  # filtered from logs.
  def self.detail(body)
    data = body.fetch("dados")
    status = data["ultimoStatus"] || {}
    office = status["gabinete"] || {}

    deputy = Deputy.find_or_initialize_by(external_id: data.fetch("id"))
    was_active = deputy.active_when_read?
    deputy.assign_attributes(
      name: deputy.name.presence || status["nome"] || data["nomeCivil"],
      electoral_name: status["nomeEleitoral"],
      civil_name: data["nomeCivil"],
      cpf: normalize_cpf(data["cpf"]),
      situation: situation_from(status),
      electoral_condition: status["condicaoEleitoral"],
      sex: data["sexo"],
      birth_date: data["dataNascimento"],
      died_on: data["dataFalecimento"],
      birth_city: data["municipioNascimento"],
      birth_state: State.find_by(abbreviation: data["ufNascimento"]),
      education: data["escolaridade"],
      website_url: HttpUrl.sanitize(data["urlWebsite"]),
      social_urls: Array(data["redeSocial"]).filter_map { |url| HttpUrl.sanitize(url) },
      office_building: office["predio"],
      office_room: office["sala"],
      office_floor: office["andar"],
      office_phone: office["telefone"],
      office_email: office["email"],
      email: deputy.email.presence || status["email"],
      photo_url: deputy.photo_url.presence || HttpUrl.sanitize(status["urlFoto"]),
      uri: deputy.uri.presence || data["uri"],
      details_fetched_at: Time.current,
      **seat_from(status, deputy)
    )
    # Ceasing to be active is what earns a deputy their final refresh (going on leave does not).
    # Saved with the new situation: a retry would no longer know they had been active.
    if was_active && deputy.situation && !deputy.active?
      deputy.assign_attributes(left_at: Time.current, final_refreshed_at: nil)
    end
    deputy.save!
    deputy.close_open_office_periods
    deputy
  end

  # The API still answers "Exercício" for some who sat in legislatures long over: their term ended.
  def self.situation_from(status)
    return status["situacao"] unless status["situacao"] == Deputy::IN_OFFICE

    over = Legislature.where(external_id: status["idLegislatura"], ends_on: ...Date.current).exists?
    over ? Deputy::TERM_ENDED : Deputy::IN_OFFICE
  end
  private_class_method :situation_from

  # Party, state and legislature from "ultimoStatus" (its uriPartido is null, hence the abbreviation). Someone
  # who left may have a party we don't keep: better none than an older one. A deputy in office keeps what the list
  # said when the details can't be matched.
  def self.seat_from(status, deputy)
    party = Party.find_by(identifier: status["siglaPartido"]) if status["siglaPartido"].present?
    party ||= deputy.party if status["siglaPartido"].blank? || status["situacao"] == Deputy::IN_OFFICE
    {
      party: party,
      state: State.find_by(abbreviation: status["siglaUf"]) || deputy.state,
      legislature: Legislature.find_by(external_id: status["idLegislatura"]) || deputy.legislature
    }
  end
  private_class_method :seat_from

  # The CPF as 11 digits ("677.666.924-49" -> "67766692449"), or nil if it isn't one.
  def self.normalize_cpf(value)
    digits = value.to_s.gsub(/\D/, "")
    digits if digits.length == 11
  end

  # A party leader block (GET /partidos/{id} -> status.lider) is enough to create a
  # placeholder deputy, completed later by the deputies fetch.
  def self.from_party_leader(lider, party:)
    external_id = Camara::Client.id_from_uri(lider.fetch("uri"))
    Deputy.find_by(external_id: external_id) || Deputy.create!(
      external_id: external_id,
      name: lider.fetch("nome"),
      photo_url: HttpUrl.sanitize(lider["urlFoto"]),
      uri: lider["uri"],
      party: party,
      state: State.find_by(abbreviation: lider["uf"]),
      legislature: Legislature.find_by(external_id: lider["idLegislatura"])
    )
  rescue ActiveRecord::RecordNotUnique
    Deputy.find_by!(external_id: external_id)
  end
end
