# Error pages in the site's own layout. Rails sends failed requests here
# (config.exceptions_app = routes), so 404, 422 and 500 look like the rest of the site.
# Deliberately independent of ApplicationController (no browser check, no callbacks that
# could fail): if rendering still fails, the static public/500.html is served instead.
class ErrorsController < ActionController::Base
  include Localizable

  layout "application"

  CODES = [ 400, 404, 406, 422, 429, 500 ].freeze

  rescue_from(StandardError) do |error|
    IssueReporter.error("Error page failed to render: #{error.class}: #{error.message}",
                        fingerprint: "error-page")
    render file: Rails.public_path.join("500.html"), layout: false, status: :internal_server_error
  end

  def show
    @code = params[:code].to_i
    response.set_header("X-Robots-Tag", "noindex")
    render status: @code
  end
end
