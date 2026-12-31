# Synchronous fetches from the Câmara API (rake is not a web request): each call
# waits out the throttle via Camara::SyncFetch. Production refreshes happen in the
# daily Sidekiq chain starting at FetchStatesJob instead.
namespace :fetch do
  desc "Fetch every enabled news feed (config/news_sources.yml); SOURCE=key for one"
  task news: :environment do
    sources = NewsSource.enabled.select { |source| ENV["SOURCE"].blank? || source.key == ENV["SOURCE"] }
    abort "unknown or disabled news source #{ENV['SOURCE']}" if sources.empty?

    sources.each do |source|
      puts "#{source.key}: #{NewsFeedFetch.call(source)} articles"
    rescue News::Error, News::Throttled => e
      warn "#{source.key}: #{e.message}" # one failing outlet never blocks the others
    end
  end

  desc "Fetch states (UFs) from the Câmara API"
  task states: :environment do
    Camara::SyncFetch.new.fetch_states
  end

  desc "Fetch legislatures from the Câmara API"
  task legislatures: :environment do
    Camara::SyncFetch.new.fetch_legislatures
  end

  desc "Fetch all parties from the Câmara API into the parties table"
  task parties: :environment do
    Camara::SyncFetch.new.fetch_parties
  end

  desc "Fetch the deputies list (links parties, states and legislatures; needs those fetched first)"
  task deputies: :environment do
    Camara::SyncFetch.new.fetch_deputies
  end

  desc "Fetch party leaders (/partidos/{id})"
  task party_details: :environment do
    Camara::SyncFetch.new.fetch_party_details
  end

  desc "Fetch each party's members by legislature (needs parties and legislatures)"
  task party_members: :environment do
    Camara::SyncFetch.new.fetch_party_members
  end

  desc "Fetch the time of presentation of bills stored without it"
  task proposition_times: :environment do
    Camara::SyncFetch.new.fetch_proposition_times
  end

  desc "Fetch full deputy details (/deputados/{id}); FORCE=1 refetches deputies already fetched"
  task deputy_details: :environment do
    Camara::SyncFetch.new.fetch_deputy_details(force: ENV["FORCE"].present?)
  end

  desc "Fetch who sat in each legislature (needs legislatures and deputies; feeds the years in service)"
  task legislature_members: :environment do
    Camara::SyncFetch.new.fetch_legislature_members
  end

  desc "Fetch this month's statistics for every deputy: office periods, bills, " \
       "the status of this month's bills, spending (resumes where it stopped)"
  task stats: :environment do
    Camara::SyncFetch.new.fetch_current_stats
  end

  desc "Fetch the next batch of statistics history (older bill statuses and spending, " \
       "back to 2009) of LIMIT=n deputies (default 5)"
  task stats_history: :environment do
    Camara::SyncFetch.new.fetch_stats_history(limit: (ENV["LIMIT"] || 5).to_i)
  end

  desc "Fetch this month's and last month's votings and how the deputies voted"
  task votings: :environment do
    Camara::SyncFetch.new.fetch_votings
  end

  desc "Fetch the next MONTHS=n months (default 1) of voting history, newest first"
  task votings_history: :environment do
    Camara::SyncFetch.new.fetch_votings_history(limit: (ENV["MONTHS"] || 1).to_i)
  end

  desc "Fetch LIMIT=n (default 20) deputies we miss (voters, authors), then the votings waiting for them"
  task unknown_deputies: :environment do
    Camara::SyncFetch.new.fetch_unknown_deputies(limit: (ENV["LIMIT"] || 20).to_i)
  end

  desc "Import the TSE's candidates and declared assets, every election, one file at a time (FORCE=1: all again)"
  task elections: :environment do
    ElectionFilePlan.refresh(force: ENV["FORCE"].present?)
    while (file = ElectionFile.claim_next)
      begin
        ElectionFileImporter.import(file)
      rescue StandardError
        file.update_columns(started_at: nil)
        raise
      end
      puts "#{file.election_year} #{file.kind}: #{file.rows_count} rows"
    end
    Candidacy.link_deputies
  end

  desc "Fetch everything above, in dependency order (takes several minutes)"
  task all: :environment do
    Camara::SyncFetch.new.fetch_all
  end
end
