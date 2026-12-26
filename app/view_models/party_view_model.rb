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

  # --- Bills -----------------------------------------------------------------

  def years = @years ||= facets.keys.filter_map(&:first).uniq.sort.reverse
  def types = @types ||= facets.keys.map(&:last).uniq.sort

  def year = (Integer(@year_param, 10, exception: false).presence_in(years))
  def type = @type_param.presence_in(types)

  def bills
    @bills ||= begin
      scope = PartyAttribution.party_bills(party)
      scope = scope.where(year: year) if year
      scope = scope.where(type_code: type) if type
      total = facets.sum { |(y, t), count| (year.nil? || y == year) && (type.nil? || t == type) ? count : 0 }
      Paginated.new(scope.order(presented_on: :desc, id: :desc), page: @page, total: total)
    end
  end

  # The filters to keep while paging.
  def query = { uf: state&.abbreviation, ano: year, tipo: type }.compact

  private

  # { [year, type] => bills }: the filters' options and every total from one query.
  def facets = @facets ||= PartyAttribution.party_bills(party).group(:year, :type_code).count

  def in_office = Deputy.where(party_id: party.id, situation: IN_OFFICE)
end
