# Synchronous fetches from the Câmara API (rake is not a web request): each call
# waits out the throttle via Camara::SyncFetch. Production refreshes happen in the
# daily Sidekiq chain starting at FetchStatesJob instead.
namespace :fetch do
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

  desc "Fetch full deputy details (/deputados/{id}); FORCE=1 refetches deputies already fetched"
  task deputy_details: :environment do
    Camara::SyncFetch.new.fetch_deputy_details(force: ENV["FORCE"].present?)
  end

  desc "Fetch when each deputy was in office (/deputados/{id}/historico); FORCE=1 refetches all"
  task deputy_histories: :environment do
    Camara::SyncFetch.new.fetch_deputy_histories(force: ENV["FORCE"].present?)
  end

  desc "Fetch the bills each deputy authored (/proposicoes); FORCE=1 refetches all"
  task propositions: :environment do
    Camara::SyncFetch.new.fetch_propositions(force: ENV["FORCE"].present?)
  end

  desc "Fetch where bills stand (/proposicoes/{id}), newest first; LIMIT=n for a slice"
  task proposition_statuses: :environment do
    Camara::SyncFetch.new.fetch_proposition_statuses(limit: ENV["LIMIT"]&.to_i)
  end

  desc "Fetch monthly spending (/deputados/{id}/despesas), newest month first; LIMIT=n for a slice"
  task expenses: :environment do
    Camara::SyncFetch.new.fetch_expenses(limit: ENV["LIMIT"]&.to_i)
  end

  desc "Fetch the statistics sources (histories, bills, statuses, spending); LIMIT=n limits statuses and spending"
  task stats: :environment do
    Camara::SyncFetch.new.fetch_stats(limit: ENV["LIMIT"]&.to_i)
  end

  desc "Fetch everything above, in dependency order (takes several minutes)"
  task all: :environment do
    Camara::SyncFetch.new.fetch_all
  end
end
