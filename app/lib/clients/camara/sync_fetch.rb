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
      fetch_current_stats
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

    # Statistics of the current legislature for every deputy (the same steps as StatsChain,
    # worked out from the database, so it resumes where it stopped). Slow the first time.
    def fetch_current_stats
      each_with_progress("current legislature stats", Deputy.order(:id)) do |deputy|
        while (step = StatsChain.next_step(deputy))
          run_stats_step(step, deputy)
        end
      end
    end

    # The statistics history of the next `limit` deputies that still need it (what
    # FetchDeputyBackfillJob does, a deputy at a time): older bill statuses and spending back to 2009.
    def fetch_stats_history(limit: 5)
      scope = Deputy.where.not(history_fetched_at: nil).where(backfill_completed_at: nil).order(:id).limit(limit)
      each_with_progress("history", scope) do |deputy|
        while (step = StatsChain.next_step(deputy, window: :history))
          run_stats_step(step, deputy)
        end
        deputy.update_columns(backfill_completed_at: Time.current)
      end
    end

    private

    def patiently(&) = Patiently.call(&)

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

    # One StatsChain step, done now instead of queued.
    def run_stats_step(step, deputy)
      id, year, month = step.arguments
      case step.kind
      when :history
        OfficePeriodImporter.history(deputy, patiently { @client.deputy_history(id) })
      when :propositions
        each_page_of(->(page) { @client.deputy_propositions(id, page: page) }) { |body| PropositionImporter.listing(deputy, body) }
        deputy.update_columns(propositions_fetched_at: Time.current)
      when :status
        PropositionImporter.status(Proposition.find_by!(external_id: id), patiently { @client.proposition(id) })
      when :expenses
        page = 0
        each_page_of(->(number) { @client.deputy_expenses(id, year: year, month: month, page: number, legislature: Legislature.external_id_on(Date.new(year, month, 1))) }) do |body|
          ExpenseImporter.page(deputy, year, month, page += 1, body)
        end
      end
    end

    def each_page_of(fetch)
      page = 1
      loop do
        body = patiently { fetch.call(page) }
        yield body
        break unless Client.next_page?(body)

        page += 1
      end
    end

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
