module Camara
  # The API call failed (network, timeout, 4xx/5xx). Safe to retry with backoff.
  class Error < StandardError; end
end
