# Keeps personal data out of what we send to Sentry. The SDK already leaves out IPs, cookies and users
# (send_default_pii is off); this also drops the query string of the request (search terms, filters), the request
# body, and every value written into SQL, quoted or numeric: statements are not prepared, so a trace's queries (and a
# database error's message) would otherwise carry names, e-mail addresses and ids, i.e. who follows whom. What is left
# is the statement's shape, which is what performance work needs. SQL doesn't reach breadcrumbs: no breadcrumb logger
# is configured (a spec checks it).
module ErrorReporting
  # A quoted string, or a number that is not part of a name (t1, int8) or a placeholder ($1).
  SQL_LITERAL = /'(?:[^']|'')*'|(?<![\w$.])-?\d+(?:\.\d+)?(?:e[+-]?\d+)?(?!\w)/i
  # Messages about these tables carry the values of a person's rows.
  ABOUT_PEOPLE = /users|follows|user_id/
  EMAIL = /[^\s"'()<>=,;:]+@[^\s"'()<>=,;:]+/

  module_function

  def scrub(event)
    scrub_request(event)
    scrub_spans(event)
    scrub_exceptions(event)
    event.user = {} if event.respond_to?(:user=)
    event
  end

  def scrub_request(event)
    request = event.respond_to?(:request) ? event.request : nil
    return unless request

    request.query_string = nil
    request.url = request.url.to_s.sub(/[?#].*\z/m, "") if request.url
    # Never the form contents or cookies: the login token and Google's codes travel there.
    request.data = nil
    request.cookies = nil
    request.headers&.delete("Cookie")
    request.headers&.delete("Referer")
  end

  def scrub_spans(event)
    return unless event.respond_to?(:spans)

    Array(event.spans).each do |span|
      next unless span[:op].to_s.start_with?("db") && span[:description]

      span[:description] = span[:description].gsub(SQL_LITERAL, "?")
    end
  end

  def scrub_exceptions(event)
    return unless event.respond_to?(:exception) && event.exception

    event.exception.values.each do |exception|
      next unless exception.value

      value = exception.value.gsub(EMAIL, "[email]")
      value = value.gsub(SQL_LITERAL, "?") if value.match?(ABOUT_PEOPLE)
      exception.value = value
    end
  end
end
