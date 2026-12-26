# Keeps personal data out of what we send to Sentry. The SDK already leaves out IPs,
# cookies, bodies and users (send_default_pii is off); this also drops the query string
# of the request (search terms, filters) from error and performance events.
module ErrorReporting
  module_function

  def scrub(event)
    request = event.respond_to?(:request) ? event.request : nil
    if request
      request.query_string = nil
      request.url = request.url.to_s.sub(/[?#].*\z/m, "") if request.url
      # Never the form contents or cookies: names, addresses, codes and the login token travel there.
      request.data = nil
      request.cookies = nil
    end
    event.user = {} if event.respond_to?(:user=)
    event
  end
end
