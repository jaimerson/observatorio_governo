# Error pages in the site's own layout. Rails sends failed requests here
# (config.exceptions_app = routes), so 404, 422 and 500 look like the rest of the site.
# Deliberately independent of ApplicationController (no browser check, no callbacks that
# could fail): if rendering still fails, the static public/500.html is served instead.
class ErrorsController < ActionController::Base
  include Localizable

  layout "application"

  CODES = [ 400, 404, 406, 422, 429, 500 ].freeze

  # Query parameters worth having in a report. Everything else is left out, above all what was searched for.
  REPORTED_PARAMS = %w[locale pagina ano mes uf partido].freeze
  # And only values of this shape, so that nothing like an address or a sentence gets through under those names.
  REPORTED_VALUE = /\A[\p{L}\d_*-]{1,20}\z/

  rescue_from(StandardError) do |error|
    IssueReporter.error("Error page failed to render: #{error.class}: #{error.message}",
                        fingerprint: "error-page", url: original_url)
    render file: Rails.public_path.join("500.html"), layout: false, status: :internal_server_error
  end

  def show
    @code = params[:code].to_i
    response.set_header("X-Robots-Tag", "noindex")
    # Always the HTML page: a missing stylesheet or image asks for a format there is no template for.
    render status: @code, formats: :html, content_type: "text/html"
  end

  private

  # The address that failed: Sentry no longer has the request here, and the path is by now "/404" or the like.
  def original_url
    path = request.env["action_dispatch.original_path"] || request.path
    path = CGI.unescape(path).scrub.gsub(%r{[^/]*@[^/]*}, "[email]").truncate(300) # whole segments with an @
    query = Rack::Utils.parse_query(request.query_string).slice(*REPORTED_PARAMS)
                       .select { |_, value| value.to_s.scrub.match?(REPORTED_VALUE) }
    query.empty? ? path : "#{path}?#{query.to_query}"
  rescue StandardError
    nil # never lose the report over its address
  end
end
