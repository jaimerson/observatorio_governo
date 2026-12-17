# A member of a legislative house, as published by the Câmara dos Deputados
# open-data API (GET /deputados for the list, GET /deputados/{id} for details).
# Written only by background jobs; searched through Elasticsearch (Searchkick).
#
# `kind` says which house: the Câmara API only serves federal deputies, so every
# imported row is "federal" today; "state" is reserved for state assemblies.
class Deputy < ApplicationRecord
  # Index kept fresh asynchronously (Active Job -> Sidekiq); `word_start` fields
  # power autocomplete. `search_text` lets a query mix attributes ("maria PT").
  searchkick callbacks: :async,
             word_start: %i[name electoral_name party_identifier state_abbreviation search_text],
             text_start: %i[name]

  enum :kind, { federal: "federal", state: "state" }, prefix: true, default: "federal"

  belongs_to :party, optional: true
  belongs_to :state, optional: true
  belongs_to :legislature, optional: true
  belongs_to :birth_state, class_name: "State", optional: true
  # The party this deputy currently leads, if any.
  has_one :led_party, class_name: "Party", foreign_key: :leader_id, inverse_of: :leader, dependent: :nullify

  validates :external_id, presence: true, uniqueness: true
  validates :name, presence: true

  scope :alphabetical, -> { order(:name) }
  scope :search_import, -> { includes(:party, :state) }

  # --- Persistence (called from jobs) ---------------------------------------

  # Upserts one page of GET /deputados (the parsed body), linking party, state
  # and legislature by their API ids. Leaves detail columns untouched.
  def self.import_page(body)
    parties = Party.pluck(:external_id, :id).to_h
    states = State.pluck(:abbreviation, :id).to_h
    legislatures = Legislature.pluck(:external_id, :id).to_h

    rows = body.fetch("dados").map do |item|
      attributes_from_api(item).merge(
        party_id: parties[Camara::Client.id_from_uri(item["uriPartido"])],
        state_id: states[item["siglaUf"]],
        legislature_id: legislatures[item["idLegislatura"]]
      )
    end
    return 0 if rows.empty?

    upsert_all(rows, unique_by: :external_id)
    reindex_records(rows.pluck(:external_id)) # upsert_all skips callbacks
    rows.size
  end

  def self.attributes_from_api(item)
    {
      external_id: item.fetch("id"),
      kind: "federal",
      name: item.fetch("nome"),
      email: item["email"],
      photo_url: http_url(item["urlFoto"]),
      uri: item["uri"]
    }
  end

  # Applies GET /deputados/{id}, including the CPF the API publishes. The CPF is
  # sensitive: it is never rendered, never part of `search_data`, and filtered from logs.
  def self.import_detail(body)
    data = body.fetch("dados")
    status = data["ultimoStatus"] || {}
    office = status["gabinete"] || {}

    deputy = find_or_initialize_by(external_id: data.fetch("id"))
    deputy.update!(
      name: deputy.name.presence || status["nome"] || data["nomeCivil"],
      electoral_name: status["nomeEleitoral"],
      civil_name: data["nomeCivil"],
      cpf: normalize_cpf(data["cpf"]),
      situation: status["situacao"],
      electoral_condition: status["condicaoEleitoral"],
      sex: data["sexo"],
      birth_date: data["dataNascimento"],
      died_on: data["dataFalecimento"],
      birth_city: data["municipioNascimento"],
      birth_state: State.find_by(abbreviation: data["ufNascimento"]),
      education: data["escolaridade"],
      website_url: http_url(data["urlWebsite"]),
      social_urls: Array(data["redeSocial"]).filter_map { |url| http_url(url) },
      office_building: office["predio"],
      office_room: office["sala"],
      office_floor: office["andar"],
      office_phone: office["telefone"],
      office_email: office["email"],
      email: deputy.email.presence || status["email"],
      photo_url: deputy.photo_url.presence || http_url(status["urlFoto"]),
      details_fetched_at: Time.current
    )
    deputy
  end

  # The CPF as 11 digits ("677.666.924-49" -> "67766692449"), or nil if it isn't one.
  def self.normalize_cpf(value)
    digits = value.to_s.gsub(/\D/, "")
    digits if digits.length == 11
  end

  # Only plain http(s) URLs are kept: values come from a third party and end up in
  # links, so `javascript:` and friends must never be stored.
  def self.http_url(value)
    uri = URI.parse(value.to_s.strip)
    value.to_s.strip if uri.is_a?(URI::HTTP) && uri.host.present?
  rescue URI::InvalidURIError
    nil
  end

  # A party leader block (GET /partidos/{id} -> status.lider) is enough to create
  # a placeholder deputy, completed later by the deputies fetch.
  def self.find_or_create_from_leader(lider, party:)
    external_id = Camara::Client.id_from_uri(lider.fetch("uri"))
    find_by(external_id: external_id) || create!(
      external_id: external_id,
      name: lider.fetch("nome"),
      photo_url: http_url(lider["urlFoto"]),
      uri: lider["uri"],
      party: party,
      state: State.find_by(abbreviation: lider["uf"]),
      legislature: Legislature.find_by(external_id: lider["idLegislatura"])
    )
  rescue ActiveRecord::RecordNotUnique
    find_by!(external_id: external_id)
  end

  # Queues an index update for rows written with upsert_all. No-op when Searchkick
  # callbacks are off (the test suite turns them off except in search specs).
  def self.reindex_records(external_ids)
    return unless Searchkick.callbacks?

    where(external_id: external_ids).reindex(mode: :async)
  end

  # Details are refreshed weekly; the list is refreshed daily.
  def self.needing_details(older_than: 7.days)
    where(details_fetched_at: nil).or(where(details_fetched_at: ...older_than.ago))
  end

  # --- Presentation / search ------------------------------------------------

  def to_param = "#{id}-#{name.parameterize}"

  def leader? = led_party.present?

  def search_data
    {
      name: name,
      electoral_name: electoral_name,
      civil_name: civil_name,
      party_identifier: party&.identifier,
      party_name: party&.name,
      state_abbreviation: state&.abbreviation,
      state_name: state&.name,
      kind: kind,
      party_id: party_id,
      state_id: state_id,
      search_text: [ name, electoral_name, party&.identifier, state&.abbreviation, state&.name ].compact.uniq.join(" ")
    }
  end
end
