redis_config = { url: ENV.fetch("REDIS_URL", "redis://localhost:6379/0") }

Sidekiq.configure_client { |config| config.redis = redis_config }

Sidekiq.configure_server do |config|
  config.redis = redis_config

  # Recurring jobs (sidekiq-cron). Times are in the Rails time zone unless the
  # cron line names one. Loaded on boot; entries removed here are removed from Redis.
  config.on(:startup) do
    Sidekiq::Cron::Job.load_from_hash!(
      "fetch_parties" => {
        "cron" => "0 3 * * * America/Sao_Paulo", # daily, off-peak
        "class" => "FetchPartiesJob",
        "queue" => "default",
        "active_job" => true
      }
    )
  end
end
