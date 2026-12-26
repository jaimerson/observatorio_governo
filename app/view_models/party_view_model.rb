# A party's page: its members in office (optionally of one state), figures worked out from our data and the bills its
# members presented while in it. Spending and bills count by the party on their date (PartyAttribution), not by who is
# in the party today. Built from the whitelisted params (uf, ano, tipo, pagina).
class PartyViewModel
  IN_OFFICE = "Exercício".freeze
  CACHE_FOR = 1.hour

  Spending = Data.define(:cents, :deputies, :from) do
    def average_cents = (cents / deputies if deputies.positive?)
  end

  attr_reader :party

  def initialize(party, params = {})
    @party = party
    @state_code = params[:uf].to_s
    @year_param = params[:ano].to_s
    @type_param = params[:tipo].to_s
    @page = params[:pagina]
  end

  def leader = party.leader

  # --- Members ---------------------------------------------------------------

  def state = @state ||= states.find { |state| state.abbreviation == @state_code.upcase }

  def members
    @members ||= begin
      scope = in_office.includes(:party, :state).alphabetical
      state ? scope.where(state_id: state.id) : scope
    end.to_a
  end

  def members_total = @members_total ||= members_by_state.sum { |_, count| count }

  # [[State, count], ...], biggest first: also what the state filter offers.
  def members_by_state
    @members_by_state ||= begin
      counts = in_office.group(:state_id).count
      State.where(id: counts.keys).map { |state| [ state, counts[state.id] ] }
           .sort_by { |state, count| [ -count, state.abbreviation ] }
    end
  end

  def states = members_by_state.map(&:first).sort_by(&:abbreviation)

  # --- Figures ---------------------------------------------------------------

  # Spending of the current legislature, or nil without one. The history is fetched a bit at a time, so this can be
  # short of the real figure: `members_with_full_history` says how far along we are.
  def spending
    return @spending if defined?(@spending)

    from = Legislature.where(starts_on: ..Date.current).maximum(:starts_on)
    @spending = from && Rails.cache.fetch("party_spending/#{party.id}/#{from}", expires_in: CACHE_FOR) do
      cents, deputies = PartyAttribution.party_spending(party, from: from)
      Spending.new(cents, deputies, from)
    end
  end

  def members_with_full_history = @members_with_full_history ||= in_office.where.not(backfill_completed_at: nil).count

  # --- History -------------------------------------------------------------

  Bench = Data.define(:legislature, :starts_on, :ends_on, :members)

  # The size of the bench in each legislature we have lists for, newest first.
  def benches
    @benches ||= begin
      sizes = PartyLegislatureMember.bench_sizes(party)
      years = Legislature.where(external_id: sizes.keys).index_by(&:external_id)
      sizes.to_a.reverse.map do |number, count|
        Bench.new(number, years[number]&.starts_on, years[number]&.ends_on, count)
      end
    end
  end

  # --- Bills -----------------------------------------------------------------

  def bill_list
    @bill_list ||= BillList.new(PartyAttribution.party_bills(party), year: @year_param, type: @type_param, page: @page)
  end

  # The filters to keep while paging.
  def query = { uf: state&.abbreviation, **bill_list.query }.compact

  private

  def in_office = Deputy.where(party_id: party.id, situation: IN_OFFICE)
end
