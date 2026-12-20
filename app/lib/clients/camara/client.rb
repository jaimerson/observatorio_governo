require "net/http"
require "json"

module Camara
  # Thin client for the Câmara dos Deputados open-data REST API
  # (https://dadosabertos.camara.leg.br/swagger/api.html, spec at /api/v2/api-docs).
  #
  # Every request first takes a slot from the shared Throttle. If there is none,
  # Camara::Throttled is raised immediately -- this client never sleeps -- so it
  # must only be called from background jobs, which handle the retry.
  class Client
    BASE_URL = ENV.fetch("CAMARA_API_URL", "https://dadosabertos.camara.leg.br/api/v2").freeze
    OPEN_TIMEOUT = 5
    READ_TIMEOUT = 15
    DEFAULT_RETRY_AFTER = 30

    def self.default_throttle
      @default_throttle ||= Throttle.new(
        rate: ENV.fetch("CAMARA_RATE_PER_SECOND", 2).to_f,
        burst: ENV.fetch("CAMARA_BURST", 2).to_i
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

    def initialize(throttle: self.class.default_throttle, base_url: BASE_URL)
      @throttle = throttle
      @base_url = base_url
    end

    # GET /partidos -> parsed body: {"dados" => [...], "links" => [...]}
    def parties(page: 1, per_page: 100)
      get("/partidos", pagina: page, itens: per_page, ordenarPor: "id")
    end

    # GET /referencias/uf -> all states (not paginated)
    def states = get("/referencias/uf")

    # GET /legislaturas
    def legislatures(page: 1, per_page: 100)
      get("/legislaturas", pagina: page, itens: per_page, ordem: "ASC", ordenarPor: "id")
    end

    # GET /partidos/{id}
    def party(id) = get("/partidos/#{Integer(id)}")

    # GET /deputados -> deputies of the current legislature
    def deputies(page: 1, per_page: 100)
      get("/deputados", pagina: page, itens: per_page, ordem: "ASC", ordenarPor: "id")
    end

    # GET /deputados/{id}
    def deputy(id) = get("/deputados/#{Integer(id)}")

    def get(path, params = {})
      wait = @throttle.acquire
      raise Throttled.new(wait) if wait.positive?

      uri = URI("#{@base_url}#{path}")
      uri.query = URI.encode_www_form(params) unless params.empty?
      handle(perform(uri))
    end

    private

    def perform(uri)
      request = Net::HTTP::Get.new(uri, "Accept" => "application/json", "User-Agent" => "observatorio-governo")
      Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https",
                      open_timeout: OPEN_TIMEOUT, read_timeout: READ_TIMEOUT) { |http| http.request(request) }
    rescue Timeout::Error, SystemCallError, SocketError, IOError, OpenSSL::SSL::SSLError => e
      raise Error, "#{e.class}: #{e.message}"
    end

    def handle(response)
      case response.code.to_i
      when 200..299 then JSON.parse(response.body)
      when 429 then raise Throttled.new(response["Retry-After"]&.to_f || DEFAULT_RETRY_AFTER)
      else raise Error, "HTTP #{response.code} from #{response.uri}"
      end
    rescue JSON::ParserError => e
      raise Error, "Invalid JSON: #{e.message}"
    end
  end
end
