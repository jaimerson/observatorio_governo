module Claude
  # A call failed in a way that may cure itself (rate limit, server or network trouble): worth retrying.
  class Error < StandardError; end
end
