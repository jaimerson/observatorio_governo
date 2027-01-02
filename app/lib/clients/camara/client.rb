require "net/http"
require "json"

module Camara
  # Thin client for the Câmara dos Deputados open-data REST API
  # (https://dadosabertos.camara.leg.br/swagger/api.html, spec at /api/v2/api-docs).
  #
  # Every request first takes a slot from the shared Throttle. If there is none,
  # Camara::Throttled is raised immediately -- this client never sleeps -- so it
  # must only be called from background jobs, which handle the retry.
  #
  # It then asks the shared CircuitBreaker. After an HTTP 429, a 5xx or a network
  # failure the breaker opens and further calls raise Camara::CircuitOpen (again
  # without sleeping or touching the API) until its exponential backoff ends; the
  # next call then probes, and one success resumes normal operation.
  class Client
    BASE_URL = ENV.fetch("CAMARA_API_URL", "https://dadosabertos.camara.leg.br/api/v2").freeze
    OPEN_TIMEOUT = 5
    READ_TIMEOUT = 15
    DEFAULT_RETRY_AFTER = 30
    PHOTO_HOST = "www.camara.leg.br".freeze

    def self.default_throttle
      @default_throttle ||= Throttle.new(
        rate: ENV.fetch("CAMARA_RATE_PER_SECOND", 10).to_f,
        burst: ENV.fetch("CAMARA_BURST", 10).to_i
      )
    end

    # The numeric id at the end of a resource URI
    # ("https://.../partidos/36899" -> 36899), or nil.
    def self.id_from_uri(uri)
      uri.to_s[%r{/(\d+)\z}, 1]&.to_i
    end

    # True if a paginated response links to a further page.
    def self.next_page?(body)
      body.fetch("links", []).any? { |link| link["rel"] == "next" }
    end

    def self.default_breaker
      @default_breaker ||= CircuitBreaker.new(
        base_delay: ENV.fetch("CAMARA_BREAKER_BASE_DELAY", 30).to_f,
        max_delay: ENV.fetch("CAMARA_BREAKER_MAX_DELAY", 900).to_f,
        alert_after: ENV.fetch("CAMARA_ALERT_AFTER", 5).to_i
      )
    end

    # The photos are served by the website, not the API: its trouble must not stop the API's calls, and back.
    def self.default_photo_breaker
      @default_photo_breaker ||= CircuitBreaker.new(key: "camara:photos:breaker")
    end

    # Whether a deputy's photo URL is one we may ask about (the only host the pages load photos from).
    def self.photo_url?(url)
      url.to_s.start_with?("https://#{PHOTO_HOST}/") && URI.parse(url).host == PHOTO_HOST
    rescue URI::InvalidURIError
      false
    end

    # reserved: a slot was already set aside for this client by an earlier Throttled (see
    # Throttle#reserve), so its first request goes out without asking the throttle again.
    def initialize(throttle: self.class.default_throttle, breaker: self.class.default_breaker, base_url: BASE_URL,
                   reserved: false, photo_breaker: self.class.default_photo_breaker)
      @throttle = throttle
      @breaker = breaker
      @photo_breaker = photo_breaker
      @base_url = base_url
      @reserved = reserved
    end

    # GET /partidos -> parsed body: {"dados" => [...], "links" => [...]}
    # Without `since`, only the parties with deputies now; with it, every one that had any from that date on.
    def parties(page: 1, per_page: 100, since: nil)
      dates = since ? { dataInicio: since.iso8601, dataFim: Date.current.iso8601 } : {}
      get("/partidos", { pagina: page, itens: per_page, ordenarPor: "id", **dates })
    end

    # GET /referencias/uf -> all states (not paginated)
    def states = get("/referencias/uf")

    # GET /legislaturas
    def legislatures(page: 1, per_page: 100)
      get("/legislaturas", pagina: page, itens: per_page, ordem: "ASC", ordenarPor: "id")
    end

    # GET /partidos/{id}
    def party(id) = get("/partidos/#{Integer(id)}")

    # GET /partidos/{id}/membros: the deputies who were in the party during a legislature.
    # The list of all parties has some the API answers 404 for (37999, "PSB*"): nothing to fetch there.
    def party_members(id, legislature:, page: 1)
      get("/partidos/#{Integer(id)}/membros", idLegislatura: Integer(legislature), pagina: page, itens: 100)
    rescue NotFound
      { "dados" => [] }
    end

    # GET /deputados -> deputies of the current legislature
    def deputies(page: 1, per_page: 100, legislature: nil)
      get("/deputados",
          { idLegislatura: legislature, pagina: page, itens: per_page, ordem: "ASC", ordenarPor: "id" }.compact)
    end

    # GET /deputados/{id}
    def deputy(id) = get("/deputados/#{Integer(id)}")

    # GET /deputados/{id}/historico: every status change of the mandate
    def deputy_history(id) = get("/deputados/#{Integer(id)}/historico")

    # GET /deputados/{id}/despesas for one month (quota spending); at most 100 items a page.
    # The API only answers for the current legislature unless told which one (idLegislatura);
    # an older month without it comes back empty, as if there were no spending.
    def deputy_expenses(id, year:, month:, legislature: nil, page: 1)
      get("/deputados/#{Integer(id)}/despesas",
          { ano: Integer(year), mes: Integer(month), idLegislatura: legislature, pagina: page, itens: 100,
            ordem: "ASC", ordenarPor: "dataDocumento" }.compact)
    end

    # GET /proposicoes authored by a deputy (co-authorship included), projects only, newest first.
    # The list has no status, and its codSituacao filter doesn't work, hence #proposition.
    def deputy_propositions(id, page: 1)
      get("/proposicoes", idDeputadoAutor: Integer(id), siglaTipo: Proposition::PROJECT_TYPES.join(","),
                          pagina: page, itens: 100, ordem: "DESC", ordenarPor: "id")
    end

    # GET /proposicoes of these ids, one page (see Proposition::IDS_PER_REQUEST).
    def propositions(ids)
      get("/proposicoes", id: ids.map { |id| Integer(id) }.join(","), itens: 100, ordem: "ASC", ordenarPor: "id")
    end

    # GET /proposicoes/{id}: includes statusProposicao
    def proposition(id) = get("/proposicoes/#{Integer(id)}")

    # GET /proposicoes/{id}/autores (not paginated): everyone who signed it, deputies or not.
    def proposition_authors(id) = get("/proposicoes/#{Integer(id)}/autores")

    # GET /votacoes of a date range (the API refuses more than three months), newest first.
    def votings(from:, to:, page: 1)
      get("/votacoes", dataInicio: from.iso8601, dataFim: to.iso8601, pagina: page, itens: 100,
                       ordem: "DESC", ordenarPor: "dataHoraRegistro")
    end

    # GET /votacoes/{id}: includes proposicoesAfetadas (the bills voted on). Ids look like "2579088-31".
    def voting(id) = get("/votacoes/#{voting_id(id)}")

    # GET /votacoes/{id}/votos: every deputy's vote (empty unless the voting was nominal).
    # Some votings answer 404 instead of an empty list: either way, nobody voted by name.
    def voting_votes(id)
      get("/votacoes/#{voting_id(id)}/votos")
    rescue NotFound
      { "dados" => [] }
    end

    # HEAD of a photo: true if there is an image there, false if there is not. Anything that says neither
    # (a redirect, a 403, a 5xx) raises.
    def photo?(url)
      raise ArgumentError, "not a Câmara photo: #{url.inspect}" unless self.class.photo_url?(url)

      take_slot
      @photo_breaker.allow!
      uri = URI(url)
      instrumented(uri) { handle_photo(perform(uri, Net::HTTP::Head, breaker: @photo_breaker)) }
    end

    def get(path, params = {})
      take_slot

      @breaker.allow!
      uri = URI("#{@base_url}#{path}")
      uri.query = URI.encode_www_form(params) unless params.empty?
      instrumented(uri) { handle(perform(uri)) }
    end

    private

    def voting_id(id)
      id.to_s[/\A\d+-\d+\z/] or raise ArgumentError, "not a voting id: #{id.inspect}"
    end

    # A request slot from the throttle, or Throttled. A caller that has to wait is put in line
    # (its slot is reserved for when it is due), so waiting callers don't all keep asking.
    def take_slot
      return @reserved = false if @reserved

      wait, reserved = @throttle.reserve
      return if wait.zero? && reserved

      @reserved = reserved
      raise Throttled.new(wait, reserved: reserved)
    end

    # Publishes "request.camara" (path without the query, outcome, duration) for every call
    # that got past the throttle: the log line in config/initializers/camara_instrumentation.rb
    # is how we see the real request rate and any trouble with the API's limits.
    def instrumented(uri)
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      outcome = "error"
      yield.tap { |result| outcome = result == false ? "404" : "200" } # false: #photo? found none
    rescue Throttled
      outcome = "429"
      raise
    rescue Error => e
      outcome = e.message[/HTTP (\d+)/, 1] || "error"
      raise
    ensure
      elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
      ActiveSupport::Notifications.instrument("request.camara", path: uri.path, outcome: outcome,
                                                                duration_ms: (elapsed * 1000).round)
    end

    def perform(uri, verb = Net::HTTP::Get, breaker: @breaker)
      accept = verb == Net::HTTP::Head ? "image/*" : "application/json"
      request = verb.new(uri, "Accept" => accept, "User-Agent" => "observatorio-governo")
      options = { use_ssl: uri.scheme == "https", open_timeout: OPEN_TIMEOUT, read_timeout: READ_TIMEOUT }
      Net::HTTP.start(uri.host, uri.port, **options) { |http| http.request(request) }
    rescue Timeout::Error, SystemCallError, SocketError, IOError, OpenSSL::SSL::SSLError => e
      breaker.failure(reason: e.class.name)
      raise Error, "#{e.class}: #{e.message}"
    end

    def handle_photo(response)
      code = response.code.to_i
      case code
      when 429
        retry_after = response["Retry-After"]&.to_f || DEFAULT_RETRY_AFTER
        @photo_breaker.failure(reason: "HTTP 429", retry_after: retry_after)
        raise Throttled.new(retry_after)
      when 500..599
        @photo_breaker.failure(reason: "HTTP #{code}")
        raise Error, "HTTP #{code} from #{response.uri}"
      end

      @photo_breaker.success
      return response["Content-Type"].to_s.start_with?("image/") if code == 200
      return false if [ 404, 410 ].include?(code)

      raise Error, "HTTP #{code} from #{response.uri}"
    end

    # Reports the outcome to the breaker: 429, 5xx (and network errors, in #perform)
    # are outages; any other answer, even a 404, shows the API is up.
    def handle(response)
      code = response.code.to_i
      case code
      when 200..299
        @breaker.success
        JSON.parse(response.body)
      when 429
        retry_after = response["Retry-After"]&.to_f || DEFAULT_RETRY_AFTER
        @breaker.failure(reason: "HTTP 429", retry_after: retry_after)
        raise Throttled.new(retry_after)
      when 500..599
        @breaker.failure(reason: "HTTP #{code}")
        raise Error, "HTTP #{code} from #{response.uri}"
      else
        @breaker.success
        raise (code == 404 ? NotFound : Error), "HTTP #{code} from #{response.uri}"
      end
    rescue JSON::ParserError => e
      raise Error, "Invalid JSON: #{e.message}"
    end
  end
end
