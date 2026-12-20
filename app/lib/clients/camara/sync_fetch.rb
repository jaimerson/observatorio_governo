module Camara
  # Blocking equivalents of the Fetch…Job classes, for rake tasks and the console.
  # Never use from a web request: it sleeps through the throttle (Patiently).
  class SyncFetch
    PROGRESS_EVERY = 25

    def initialize(client: Client.new, out: $stdout)
      @client = client
      @out = out
      @out.sync = true if @out.respond_to?(:sync=)
    end

    # Everything, in dependency order.
    def fetch_all
      fetch_states
      fetch_legislatures
      fetch_parties
      fetch_deputies
      fetch_party_details
      fetch_deputy_details
    end

    # The statistics sources, in dependency order. Slow: use LIMIT to do a slice.
    def fetch_stats(limit: nil)
      fetch_deputy_histories
      fetch_propositions
      fetch_proposition_statuses(limit: limit)
      fetch_expenses(limit: limit)
    end

    # When each deputy was in office (only deputies not fetched in the last week, unless `force`).
    def fetch_deputy_histories(force: false)
      scope = force ? Deputy.order(:id) : Deputy.needing_history.order(:id)
      each_with_progress("deputy histories", scope) do |deputy|
        OfficePeriodImporter.history(deputy, patiently { @client.deputy_history(deputy.external_id) })
      end
    end

    # The bills each deputy authored.
    def fetch_propositions(force: false)
      scope = force ? Deputy.order(:id) : Deputy.needing_propositions.order(:id)
      each_with_progress("deputy propositions", scope) do |deputy|
        page = 1
        loop do
          body = patiently { @client.deputy_propositions(deputy.external_id, page: page) }
          PropositionImporter.listing(deputy, body)
          break unless Client.next_page?(body)

          page += 1
        end
        deputy.update_columns(propositions_fetched_at: Time.current)
      end
    end

    # Where each bill stands, newest first (one call per bill).
    def fetch_proposition_statuses(limit: nil)
      each_with_progress("proposition statuses", limited(Proposition.needing_status, limit)) do |proposition|
        PropositionImporter.status(proposition, patiently { @client.proposition(proposition.external_id) })
      end
    end

    # Monthly spending, newest month first.
    def fetch_expenses(limit: nil)
      items = ExpensePlan.call(limit: limit || Float::INFINITY)
      each_with_progress("expense months", items) do |item|
        page = 1
        loop do
          body = patiently { @client.deputy_expenses(item.deputy.external_id, year: item.year, month: item.month, page: page) }
          ExpenseImporter.page(item.deputy, item.year, item.month, page, body)
          break unless Client.next_page?(body)

          page += 1
        end
      end
    end

    def fetch_states
      count = StateImporter.all(patiently { @client.states })
      @out.puts "states: #{count}"
    end

    def fetch_legislatures
      each_page("legislatures", ->(page) { @client.legislatures(page: page) }, LegislatureImporter.method(:page))
    end

    def fetch_parties
      each_page("parties", ->(page) { @client.parties(page: page) }, PartyImporter.method(:page))
    end

    def fetch_deputies
      each_page("deputies", ->(page) { @client.deputies(page: page) }, DeputyImporter.method(:page))
    end

    def fetch_party_details
      each_with_progress("party details", Party.order(:id)) do |party|
        PartyImporter.detail(party, patiently { @client.party(party.external_id) })
      end
    end

    # Only deputies with missing or week-old details, unless `force`.
    def fetch_deputy_details(force: false)
      scope = force ? Deputy.order(:id) : Deputy.needing_details.order(:id)
      each_with_progress("deputy details", scope) do |deputy|
        DeputyImporter.detail(patiently { @client.deputy(deputy.external_id) })
      end
    end

    private

    def patiently(&) = Patiently.call(&)

    def limited(scope, limit) = limit ? scope.limit(limit) : scope

    def each_page(label, fetch, import)
      page = 1
      total = 0
      loop do
        body = patiently { fetch.call(page) }
        total += import.call(body)
        break unless Client.next_page?(body)

        page += 1
      end
      @out.puts "#{label}: #{total}"
    end

    def each_with_progress(label, scope)
      records = scope.to_a
      records.each_with_index do |record, i|
        yield record
        @out.puts "#{label}: #{i + 1}/#{records.size}" if ((i + 1) % PROGRESS_EVERY).zero? || i + 1 == records.size
      end
      @out.puts "#{label}: nothing to do" if records.empty?
    end
  end
end
