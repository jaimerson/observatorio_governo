# A state's page: its sitting deputies (optionally of one party), figures about that bench and the bills they authored.
# The bench is whoever sits for the state today, so figures and bills are those of these deputies.
# Built from the whitelisted params (partido, ano, tipo, pagina).
class StateViewModel
  CACHE_FOR = 1.hour

  Spending = Data.define(:cents, :deputies, :from) do
    def average_cents = (cents / deputies if deputies.positive?)
  end

  attr_reader :state

  def initialize(state, params = {})
    @state = state
    @party_code = params[:partido].to_s
    @year_param = params[:ano].to_s
    @type_param = params[:tipo].to_s
    @page = params[:pagina]
  end

  def party = @party ||= parties.find { |party| party.identifier.casecmp?(@party_code) }

  def members
    @members ||= begin
      scope = in_office.includes(:party, :state).alphabetical
      party ? scope.where(party_id: party.id) : scope
    end.to_a
  end

  def members_total = @members_total ||= in_office.count

  # [[Party, count], ...], biggest first; deputies without a party are not in it.
  def members_by_party
    @members_by_party ||= begin
      counts = in_office.where.not(party_id: nil).group(:party_id).count
      Party.where(id: counts.keys).map { |party| [ party, counts[party.id] ] }
           .sort_by { |party, count| [ -count, party.identifier ] }
    end
  end

  def parties = members_by_party.map(&:first).sort_by(&:identifier)

  # Spending of the current legislature, or nil without one. See PartyViewModel#spending about coverage.
  def spending
    return @spending if defined?(@spending)

    from = Legislature.where(starts_on: ..Date.current).maximum(:starts_on)
    @spending = from && Rails.cache.fetch("state_spending/#{state.id}/#{from}", expires_in: CACHE_FOR) do
      spent_since(from)
    end
  end

  def members_with_full_history = @members_with_full_history ||= in_office.where.not(backfill_completed_at: nil).count

  def bill_list
    authored = PropositionAuthorship.where(deputy_id: in_office.select(:id)).select(:proposition_id)
    @bill_list ||= BillList.new(Proposition.projects.where(id: authored),
                                year: @year_param, type: @type_param, page: @page)
  end

  def query = { partido: party&.identifier, **bill_list.query }.compact

  private

  def in_office = Deputy.where(state_id: state.id, situation: PartyViewModel::IN_OFFICE)

  def spent_since(from)
    scope = Expense.joins(:expense_month).where(expense_months: { deputy_id: in_office.select(:id) })
                   .where("#{PartyAttribution::SPENT_ON} >= ?", from)
    cents, deputies = scope.pick(Arel.sql("SUM(expenses.document_cents - expenses.disallowed_cents), " \
                                          "COUNT(DISTINCT expense_months.deputy_id)"))
    Spending.new(cents.to_i, deputies.to_i, from)
  end
end
