# Counters for Rails' controller rate_limit. Shared by all web processes through Redis
# (a throwaway in-memory store in test). If Redis is down the cache store fails open:
# requests are allowed rather than the site going down.
Rails.application.config.x.rate_limit_store =
  if Rails.env.test?
    ActiveSupport::Cache::MemoryStore.new
  else
    ActiveSupport::Cache::RedisCacheStore.new(url: ENV.fetch("REDIS_URL", "redis://localhost:6379/0"),
                                              namespace: "rate_limit")
  end
