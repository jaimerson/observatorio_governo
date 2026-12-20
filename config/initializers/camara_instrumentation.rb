# One log line per call to the Câmara API that went out (see Camara::Client#instrumented), e.g.
#   camara_api path=/deputados/204549/despesas outcome=200 ms=312
# outcome is the HTTP status, "429" when the API itself pushed back, or "error" (network, timeout).
# Calls the local throttle held back never reach the API and are not logged.
ActiveSupport::Notifications.subscribe("request.camara") do |event|
  payload = event.payload
  Rails.logger.info("camara_api path=#{payload[:path]} outcome=#{payload[:outcome]} ms=#{payload[:duration_ms]}")
end
