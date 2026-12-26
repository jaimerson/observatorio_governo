# Turns Câmara API responses about bills into rows. Written only by background jobs and rake tasks.
class PropositionImporter
  # One page of GET /proposicoes for a deputy: upserts the bills (leaving any status we already
  # have untouched) and records the deputy as an author. Returns the count.
  def self.listing(deputy, body)
    items = body.fetch("dados")
    return 0 if items.empty?

    rows = items.map { |item| attributes_from_api(item) }
    Proposition.upsert_all(rows, unique_by: :external_id)

    ids = Proposition.where(external_id: rows.pluck(:external_id)).pluck(:id)
    PropositionAuthorship.insert_all(ids.map { |id| { deputy_id: deputy.id, proposition_id: id } },
                                     unique_by: %i[deputy_id proposition_id])
    rows.size
  end

  # GET /proposicoes/{id}: stores where the bill stands now.
  def self.status(proposition, body)
    status = body.dig("dados", "statusProposicao") || {}
    proposition.update!(
      status_code: status["codSituacao"],
      status_description: status["descricaoSituacao"],
      full_text_url: HttpUrl.sanitize(body.dig("dados", "urlInteiroTeor")),
      status_fetched_at: Time.current,
      status_recheck_at: nil
    )
  end

  # A page of GET /proposicoes by movement: the bills of it that we hold and that can still change. They are marked
  # to be rechecked `retry_after` from now, in case the status fetch queued for them now fails. Returns their ids.
  def self.moved(body, retry_after:)
    held = Proposition.projects.where(external_id: body.fetch("dados").pluck("id"))
                      .where("status_code IS DISTINCT FROM ?", Proposition::BECAME_LAW)
    ids = held.order(:external_id).pluck(:external_id)
    held.update_all(status_recheck_at: retry_after.from_now)
    ids
  end

  # GET /proposicoes/{id}/autores: links the bill to the deputies among its authors (the others, such as senators
  # or the Executive, have no deputy URI). Deputies we don't have are noted, to be fetched.
  def self.authors(proposition, body)
    ids = body.fetch("dados").filter_map do |author|
      Camara::Client.id_from_uri(author["uri"]) if author["uri"].to_s.match?(%r{/deputados/\d+\z})
    end
    known = Deputy.where(external_id: ids).pluck(:external_id, :id).to_h
    rows = known.values.map { |deputy_id| { deputy_id: deputy_id, proposition_id: proposition.id } }
    PropositionAuthorship.insert_all(rows, unique_by: %i[deputy_id proposition_id]) if rows.any?
    UnknownDeputy.note(ids - known.keys, proposition_id: proposition.id)
    proposition.update_columns(authors_fetched_at: Time.current)
  end

  def self.attributes_from_api(item)
    {
      external_id: item.fetch("id"),
      type_code: item.fetch("siglaTipo"),
      number: item["numero"],
      year: item["ano"],
      presented_on: parse_date(item["dataApresentacao"]),
      summary: item["ementa"]
    }
  end

  def self.parse_date(value)
    Date.iso8601(value.to_s[0, 10])
  rescue Date::Error
    nil
  end
  private_class_method :parse_date
end
