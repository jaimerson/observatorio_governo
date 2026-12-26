require "net/http"

module News
  # Fetches one outlet feed. Like Camara::Client it never sleeps and must only be called from jobs and rake tasks:
  # each host has its own throttle and circuit breaker (shared through Redis), so one failing outlet never holds
  # the others back. It sends a conditional request, refuses anything over MAX_BYTES (counted after
  # decompression) and follows redirects only within the same host, over https.
  class Client
    # :not_modified has no body; etag and last_modified are what to send next time.
    Response = Data.define(:body, :etag, :last_modified) do
      def not_modified? = body.nil?
    end

    USER_AGENT = "observatorio-governo (+https://observatoriodogoverno.com.br)".freeze
    ACCEPT = "application/rss+xml, application/atom+xml, application/xml;q=0.9, text/xml;q=0.8".freeze
    OPEN_TIMEOUT = 5
    READ_TIMEOUT = 10
    DEADLINE = 30 # a server dripping bytes can't keep a worker longer than this
    MAX_BYTES = 3.megabytes
    MAX_REDIRECTS = 2
    DEFAULT_RETRY_AFTER = 60

    def self.throttle_for(host)
      Camara::Throttle.new(rate: 0.5, burst: 2, key: "news:throttle:#{host}")
    end

    def self.breaker_for(host)
      Camara::CircuitBreaker.new(
        base_delay: 300, max_delay: 6.hours.to_i, alert_after: 5, key: "news:breaker:#{host}",
        label: "News feed #{host}",
        notifier: lambda do |info|
          IssueReporter.error("News feed unavailable: #{host}, #{info[:failures]} consecutive failures " \
                              "(#{info[:reason]})", fingerprint: [ "news-feed-unavailable", host ], **info)
        end
      )
    end

    def initialize(throttle: nil, breaker: nil)
      @throttle = throttle
      @breaker = breaker
    end

    def get(url, etag: nil, last_modified: nil)
      uri = https_uri(url)
      throttle = @throttle || self.class.throttle_for(uri.host)
      breaker = @breaker || self.class.breaker_for(uri.host)
      wait = throttle.acquire
      raise Throttled.new(wait) if wait.positive?

      breaker.allow!
      fetch(uri, breaker, { "If-None-Match" => etag, "If-Modified-Since" => last_modified }.compact_blank)
    rescue Camara::CircuitOpen => e
      raise Throttled.new(e.retry_after)
    rescue Camara::Error => e # the throttle or breaker's Redis is unreachable
      raise Error, e.message
    end

    private

    def https_uri(url)
      uri = URI.parse(url.to_s)
      raise Error, "not an https URL" unless uri.is_a?(URI::HTTPS) && uri.host.present?

      uri
    rescue URI::InvalidURIError
      raise Error, "not an https URL"
    end

    def fetch(uri, breaker, headers, redirects: 0)
      response, body = perform(uri, headers)
      case response
      when Net::HTTPNotModified
        breaker.success
        Response.new(body: nil, etag: response["ETag"] || headers["If-None-Match"],
                     last_modified: response["Last-Modified"] || headers["If-Modified-Since"])
      when Net::HTTPSuccess
        breaker.success
        Response.new(body: body, etag: response["ETag"], last_modified: response["Last-Modified"])
      when Net::HTTPRedirection
        target = redirect_target(uri, response["Location"], redirects)
        fetch(target, breaker, headers, redirects: redirects + 1)
      else
        failure(breaker, response)
      end
    rescue Timeout::Error, SystemCallError, SocketError, IOError, OpenSSL::SSL::SSLError, Zlib::Error,
           Net::HTTPBadResponse, Net::ProtocolError => e
      breaker.failure(reason: e.class.name)
      raise Error, "#{e.class} from #{uri.host}"
    end

    def redirect_target(uri, location, redirects)
      target = https_uri(URI.join(uri, location.to_s).to_s)
      if target.host != uri.host || redirects >= MAX_REDIRECTS
        raise Error, "refused redirect from #{uri.host} to #{target.host}: update config/news_sources.yml"
      end

      target
    rescue URI::Error
      raise Error, "invalid redirect from #{uri.host}"
    end

    def failure(breaker, response)
      code = response.code.to_i
      if code == 429
        retry_after = response["Retry-After"].to_i
        retry_after = DEFAULT_RETRY_AFTER unless retry_after.positive?
        breaker.failure(reason: "HTTP 429", retry_after: retry_after)
        raise Throttled.new(retry_after)
      end
      code >= 500 ? breaker.failure(reason: "HTTP #{code}") : breaker.success
      raise Error, "HTTP #{code}"
    end

    # [response, body]. The body is only read for a success, and never past MAX_BYTES.
    def perform(uri, headers)
      request = Net::HTTP::Get.new(uri, { "User-Agent" => USER_AGENT, "Accept" => ACCEPT }.merge(headers))
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: OPEN_TIMEOUT,
                                          read_timeout: READ_TIMEOUT) do |http|
        http.request(request) do |response|
          return [ response, (read_capped(response, uri, started) if response.is_a?(Net::HTTPSuccess)) ]
        end
      end
    end

    def read_capped(response, uri, started)
      body = String.new(encoding: Encoding::BINARY)
      response.read_body do |chunk|
        body << chunk
        raise Error, "feed from #{uri.host} is over #{MAX_BYTES} bytes" if body.bytesize > MAX_BYTES

        if Process.clock_gettime(Process::CLOCK_MONOTONIC) - started > DEADLINE
          raise Timeout::Error, "over #{DEADLINE}s"
        end
      end
      body
    end
  end
end
