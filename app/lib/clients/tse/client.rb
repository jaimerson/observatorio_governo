require "net/http"
require "json"

module Tse
  # The Tribunal Superior Eleitoral's open data (https://dadosabertos.tse.jus.br, a CKAN portal). It has no query API
  # for candidates, only ZIPs of CSVs on its CDN, one per election and kind: this finds and downloads them. There is
  # no rate limit to respect, but it is a public service: one file at a time (the jobs run in a chain), and generous
  # timeouts.
  #
  # Only called from background jobs and rake tasks. Hosts are fixed: the file URLs come out of the portal's JSON,
  # and we only follow them when they are https URLs on the TSE's own hosts.
  class Client
    PORTAL = "https://dadosabertos.tse.jus.br/api/3/action".freeze
    # The portal's search is paged; there are some thirty datasets, so this is generous (and a stop for a loop).
    PAGE = 100
    MAX_PAGES = 20
    HOSTS = %w[dadosabertos.tse.jus.br cdn.tse.jus.br].freeze
    OPEN_TIMEOUT = 10
    READ_TIMEOUT = 60

    # A file we can import: `kind` is :candidacies or :assets.
    RemoteFile = Data.define(:year, :kind, :url)

    KINDS = {
      candidacies: %r{/consulta_cand/consulta_cand_(\d{4})\.zip\z},
      assets: %r{/bem_candidato/bem_candidato_(\d{4})\.zip\z}
    }.freeze

    # Every election's candidates and assets files listed on the portal, oldest first.
    def files
      datasets = []
      MAX_PAGES.times do
        body = get_json("#{PORTAL}/package_search", q: "candidatos", rows: PAGE, start: datasets.size)
        page = body.dig("result", "results").to_a
        datasets.concat(page)
        break if page.empty? || datasets.size >= body.dig("result", "count").to_i
      end
      urls = datasets.flat_map { |dataset| dataset["resources"].to_a.map { |r| r["url"] } }
      urls.filter_map { |url| file_for(url) }.uniq.sort_by { |file| [ file.year, file.kind.to_s ] }
    end

    # The Last-Modified time of a file (a HEAD request), or nil if the server does not say.
    def modified_at(url)
      uri = checked(url)
      response = request(uri, Net::HTTP::Head)
      raise Error, "HEAD #{uri.path}: HTTP #{response.code}" unless response.is_a?(Net::HTTPSuccess)

      Time.httpdate(response["Last-Modified"]) if response["Last-Modified"]
    rescue ArgumentError
      nil
    end

    # Streams a file to `path` (never into memory) and checks the size against Content-Length, so a cut connection is
    # an error and not a short file. Returns its Last-Modified time, if given.
    def download(url, path)
      uri = checked(url)
      modified = nil
      request(uri, Net::HTTP::Get) do |response|
        raise Error, "GET #{uri.path}: HTTP #{response.code}" unless response.is_a?(Net::HTTPSuccess)

        modified = (Time.httpdate(response["Last-Modified"]) if response["Last-Modified"])
        File.open(path, "wb") { |file| response.read_body { |chunk| file.write(chunk) } }
        expected = response["Content-Length"]&.to_i
        size = File.size(path)
        raise Error, "GET #{uri.path}: got #{size} of #{expected} bytes" if expected && size != expected
      end
      modified
    end

    private

    def file_for(url)
      uri = URI.parse(url.to_s)
      return unless uri.is_a?(URI::HTTPS) && HOSTS.include?(uri.host)

      KINDS.each do |kind, pattern|
        match = pattern.match(uri.path)
        return RemoteFile.new(year: match[1].to_i, kind: kind, url: url) if match
      end
      nil
    rescue URI::InvalidURIError
      nil
    end

    def checked(url)
      uri = URI.parse(url.to_s)
      raise Error, "not a TSE https URL" unless uri.is_a?(URI::HTTPS) && HOSTS.include?(uri.host)

      uri
    rescue URI::InvalidURIError
      raise Error, "not a TSE https URL"
    end

    def get_json(url, params)
      uri = checked(url)
      uri.query = URI.encode_www_form(params)
      response = request(uri, Net::HTTP::Get)
      raise Error, "GET #{uri.path}: HTTP #{response.code}" unless response.is_a?(Net::HTTPSuccess)

      JSON.parse(response.body)
    rescue JSON::ParserError
      raise Error, "GET #{uri.path}: not JSON"
    end

    def request(uri, verb, &block)
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = true
      http.open_timeout = OPEN_TIMEOUT
      http.read_timeout = READ_TIMEOUT
      http.start do |connection|
        connection.request(verb.new(uri, "User-Agent" => "observatorio-governo"), &block)
      end
    rescue SocketError, SystemCallError, Timeout::Error, OpenSSL::SSL::SSLError, EOFError, IOError => e
      raise Error, "#{uri.host}: #{e.class}"
    end
  end
end
