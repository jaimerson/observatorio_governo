redis_config = { url: ENV.fetch("REDIS_URL", "redis://localhost:6379/0") }

# Recurring jobs (sidekiq-cron). Times are in the Rails time zone unless the cron
# line names one. Validated by spec/initializers/sidekiq_schedule_spec.rb.
Rails.application.config.x.sidekiq_schedule = {
  # Daily, off-peak. Starts the chain states -> legislatures -> parties ->
  # deputies -> details; each job enqueues the next when its last page is done.
  "fetch_camara_data" => {
    "cron" => "0 3 * * * America/Sao_Paulo",
    "class" => "FetchStatesJob",
    "queue" => "default",
    "active_job" => true
  },
  # This month's statistics are part of the daily chain (FetchCurrentStatsJob). Their history is
  # far too big for one run, so it is walked back a batch (a few months) per deputy per run instead.
  # Votes: this and last month every three hours, then the history a few months per run (see VotingPlan).
  "fetch_recent_votings" => {
    "cron" => "15 */3 * * *",
    "class" => "FetchRecentVotingsJob",
    "queue" => "default",
    "active_job" => true
  },
  # Candidates and the assets they declared (TSE): new election files and updates to the general elections' ones.
  # The first run, after the deploy that adds this (a data migration), imports everything back to 2006.
  "fetch_election_files" => {
    "cron" => "30 4 * * 0 America/Sao_Paulo",
    "class" => "FetchElectionFilesJob",
    "queue" => "default",
    "active_job" => true
  },
  "schedule_votings_backfill" => {
    "cron" => "5,35 * * * *",
    "class" => "ScheduleVotingsBackfillJob",
    "queue" => "default",
    "active_job" => true
  },
  # Deputies we don't have (voters, authors, members), and records still to be read, a batch at a time.
  "schedule_catch_up" => {
    "cron" => "3-59/10 * * * *",
    "class" => "ScheduleCatchUpJob",
    "queue" => "default",
    "active_job" => true
  },
  # The time of presentation of bills stored without it.
  "schedule_proposition_times" => {
    "cron" => "7-59/10 * * * *",
    "class" => "SchedulePropositionTimesJob",
    "queue" => "default",
    "active_job" => true
  },
  # Votings with voters we did not have, once those have been fetched.
  "refetch_votes" => {
    "cron" => "*/15 * * * *",
    "class" => "RefetchVotesJob",
    "queue" => "default",
    "active_job" => true
  },
  # The outlets' RSS feeds (config/news_sources.yml): each one is fetched at its own interval.
  "schedule_news_fetch" => {
    "cron" => "*/5 * * * *",
    "class" => "ScheduleNewsFetchJob",
    "queue" => "default",
    "active_job" => true
  },
  # The home feed, from our own tables: what changed lately, and once a day the whole window.
  "refresh_feed" => {
    "cron" => "3-59/10 * * * *",
    "class" => "RefreshFeedJob",
    "queue" => "default",
    "active_job" => true
  },
  "rebuild_feed" => {
    "cron" => "40 4 * * * America/Sao_Paulo",
    "class" => "RefreshFeedJob",
    "args" => [ true ],
    "queue" => "default",
    "active_job" => true
  },
  "schedule_stats_backfill" => {
    "cron" => "*/10 * * * *",
    "class" => "ScheduleStatsBackfillJob",
    "queue" => "default",
    "active_job" => true
  }
}.freeze

Sidekiq.configure_client { |config| config.redis = redis_config }

Sidekiq.configure_server do |config|
  config.redis = redis_config

  # Scheduled and retried jobs are moved to their queue by a poller (default: every
  # ~5s). Our API jobs are scheduled just under the throttle's rate; polling slowly
  # releases them in bursts that collide on it and re-throttle, so poll every second.
  config.average_scheduled_poll_interval = 1

  # `source: "schedule"` makes the hash above the single source of truth: entries
  # registered under it and no longer listed (renamed or removed) are deleted from
  # Redis, so they can't keep firing. (The hash must be a positional argument.)
  config.on(:startup) do
    Sidekiq::Cron::Job.load_from_hash!(Rails.application.config.x.sidekiq_schedule, source: "schedule")
  end
end
