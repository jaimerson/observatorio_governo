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
      fetch_party_members
      fetch_deputy_details
      fetch_legislature_members
      fetch_current_stats
      fetch_votings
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
      each_page("past parties", ->(page) { @client.parties(page: page, since: Party::EARLIEST_DATE) },
                PartyImporter.method(:past_page))
    end

    def fetch_deputies
      each_page("deputies", ->(page) { @client.deputies(page: page) }, DeputyImporter.method(:page))
    end

    def fetch_party_details
      each_with_progress("party details", Party.seated.order(:id)) do |party|
        PartyImporter.detail(party, patiently { @client.party(party.external_id) })
      end
    end

    # Each party's members in each legislature since 2003 (the size of the bench over time).
    def fetch_proposition_times
      ids = Proposition.where(presented_at: nil).order(id: :desc).pluck(:external_id)
      each_with_progress("bill times", ids.each_slice(Proposition::IDS_PER_REQUEST).to_a) do |batch|
        PropositionImporter.times(patiently { @client.propositions(batch) })
      end
    end

    def fetch_party_members
      numbers = Legislature.where(external_id: FetchPartyMembersJob::EARLIEST.., starts_on: ..Date.current)
                           .order(:external_id).pluck(:external_id)
      each_with_progress("party members", Party.under_current_names.order(:id)) do |party|
        party.all_external_ids.product(numbers).each do |source_id, number|
          page = 1
          loop do
            body = patiently { @client.party_members(source_id, legislature: number, page: page) }
            PartyImporter.members(party, source_id, number, body)
            break unless Client.next_page?(body)

            page += 1
          end
        end
      end
    end

    # Only deputies with missing or week-old details, unless `force`.
    def fetch_deputy_details(force: false)
      scope = force ? Deputy.order(:id) : Deputy.needing_details.order(:id)
      each_with_progress("deputy details", scope) do |deputy|
        check_photo(DeputyImporter.detail(patiently { @client.deputy(deputy.external_id) }))
      end
    end

    # Who sat in each legislature (needs the legislatures and deputies): for the years in service.
    def fetch_legislature_members
      each_with_progress("legislature members", FetchLegislatureMembersJob.pending.to_a) do |legislature|
        page = 0
        each_page_of(->(number) { @client.deputies(page: number, legislature: legislature.external_id) }) do |body|
          MembershipImporter.page(legislature, body)
          page += 1
        end
        MembershipImporter.finish(legislature)
      end
    end

    # This month's statistics for every deputy (the same steps as StatsChain, worked out from the
    # database, so it resumes where it stopped): office periods, bills, the status of this month's
    # bills, this month's spending.
    def fetch_current_stats
      each_with_progress("current month stats", StatsChain.pass.order(:id)) do |deputy|
        while (step = StatsChain.next_step(deputy))
          run_stats_step(step, deputy)
        end
        StatsChain.complete_final_refresh(deputy)
      end
    end

    # The next batch of history (see StatsChain::BATCH_MONTHS) of the next `limit` deputies that
    # still need it, what FetchDeputyBackfillJob does a deputy at a time.
    def fetch_stats_history(limit: 5)
      pending = Deputy.where(backfill_completed_at: nil)
                      .order(Arel.sql("backfill_requested_at ASC NULLS FIRST"), :id)
      scope = [ pending.active, pending.not_active ].flat_map { |group| group.limit(limit).to_a }.first(limit)
      each_with_progress("history batch", scope) do |deputy|
        deputy.update_columns(backfill_requested_at: Time.current)
        scope_of_batch = StatsChain::Scope.new(:history, :auto)
        while (step = StatsChain.next_step(deputy, scope: scope_of_batch))
          run_stats_step(step, deputy)
          scope_of_batch = StatsChain.resolve(deputy, scope_of_batch)
        end
        StatsChain.finish(deputy, :history)
      end
    end

    # Votings and how the deputies voted, for the given [year, month] pairs (default: this month and last),
    # newest first: what FetchVotingsJob and FetchVotingVotesJob do, one month at a time.
    def fetch_votings(months: VotingPlan.recent)
      months.each do |year, month|
        voting_month = VotingMonth.for(year, month)
        list = ->(page) { @client.votings(from: voting_month.first_day, to: voting_month.last_day, page: page) }
        each_page("votings #{month}/#{year}", list, ->(body) { VotingImporter.listing(body).size })
        voting_month.update!(listed_at: Time.current, completed_at: nil, failed_at: nil)
        each_with_progress("votes #{month}/#{year}", voting_month.votings.votes_pending.newest_first) do |voting|
          fetch_voting(voting)
        end
        voting_month.settle!
      end
    end

    # The next `limit` months of voting history (see VotingPlan), newest first.
    def fetch_votings_history(limit: 1)
      fetch_votings(months: VotingPlan.next_months(limit))
    end

    # The deputies noted as missing (see UnknownDeputy) that are not fetched yet, up to `limit`; then the votings
    # that were waiting for them. What FetchUnknownDeputyJob and RefetchVotesJob do.
    def fetch_unknown_deputies(limit: 20)
      each_with_progress("unknown deputies", UnknownDeputy.due.order(external_id: :desc).limit(limit)) do |record|
        deputy = DeputyImporter.detail(patiently { @client.deputy(record.external_id) })
        check_photo(deputy)
        UnknownDeputy.resolve(deputy)
        OfficePeriodImporter.history(deputy, patiently { @client.deputy_history(record.external_id) })
      end
      each_with_progress("votes refetched", Voting.ready_to_refetch.newest_first) { |voting| fetch_voting(voting) }
    end

    private

    # A photo that can't be checked stays unknown; it must not stop the fetch.
    def check_photo(deputy)
      return unless Client.photo_url?(deputy.photo_url)

      deputy.record_photo_availability(patiently { @client.photo?(deputy.photo_url) })
    rescue Error => e
      @out.puts "photo of deputy #{deputy.external_id}: #{e.message}"
    end

    # One voting's votes and, when some are ours, the bills it was about (and the status of new projects).
    def fetch_voting(voting)
      stored = VotingImporter.votes(voting, patiently { @client.voting_votes(voting.external_id) })
      return unless stored.positive?

      VotingImporter.detail(voting, patiently { @client.voting(voting.external_id) }).each do |external_id|
        PropositionImporter.status(Proposition.find_by!(external_id: external_id),
                                   patiently { @client.proposition(external_id) })
      end
      voting.propositions.where(authors_fetched_at: nil).find_each do |proposition|
        PropositionImporter.authors(proposition, patiently { @client.proposition_authors(proposition.external_id) })
      end
    end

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
        each_page_of(->(page) {
 @client.deputy_propositions(id, page: page) }) { |body| PropositionImporter.listing(deputy, body) }
        deputy.update_columns(propositions_fetched_at: Time.current)
      when :status
        PropositionImporter.status(Proposition.find_by!(external_id: id), patiently { @client.proposition(id) })
      when :expenses
        page = 0
        each_page_of(->(number) {
 @client.deputy_expenses(id, year: year, month: month, page: number,
                             legislature: Legislature.external_id_on(Date.new(year, month, 1))) }) do |body|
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
  end
end
