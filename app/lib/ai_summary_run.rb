# Which pass over the deputies is the current one. Each daily start takes over, so that there is never more than one
# chain of GenerateAiSummaryJob alive: one still waiting out an outage from an earlier day stops when it wakes up,
# instead of piling up and then calling the API in parallel with the others.
module AiSummaryRun
  KEY = "ai_summaries:run".freeze

  module_function

  def start = SecureRandom.hex(8).tap { |run| redis.set(KEY, run) }

  # Without a marker (Redis was emptied) a chain carries on rather than stall.
  def superseded?(run)
    current = redis.get(KEY)
    current.present? && current != run
  end

  def redis = Camara::Throttle.default_redis
end
