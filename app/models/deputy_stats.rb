# The numbers on a deputy's page, computed from what we have imported so far. The history
# arrives slowly (see ScheduleStatsBackfillJob), so every figure says how much of it is in.
# A nil result means "nothing fetched yet"; the `*_complete?` predicates mean nothing is missing.
class DeputyStats
  # `days_complete`: the deputy's own history reaches back to his first legislature, so `days` is
  # the whole time in office; otherwise it is only what the history records (a lower bound).
  Service = Data.define(:days, :since, :terms, :days_complete)

  Spending = Data.define(:legislature_cents, :total_cents, :months_done, :months_expected, :all_done, :all_expected) do
    def complete? = months_done == months_expected
    def total_complete? = all_done == all_expected
  end

  # Bills authored or co-authored. `unchecked*` are bills whose status we don't know yet.
  # `approved` = became law + awaiting the Senate (the Câmara approved both).
  Bills = Data.define(:proposed, :proposed_total, :approved, :approved_total, :became_law, :awaiting_senate,
                      :unchecked, :unchecked_total) do
    def approved_complete? = unchecked.zero?
    def approved_total_complete? = unchecked_total.zero?
  end

  attr_reader :deputy, :today

  def initialize(deputy, today: Date.current)
    @deputy = deputy
    @today = today
  end

  def legislature = @legislature ||= Legislature.current(today)

  # Time in office over every mandate. nil until we know every legislature's members (the years
  # would be wrong otherwise) and the deputy's own history.
  def service
    return if periods.empty? || Legislature.where(members_fetched_at: nil).exists?

    sat_in = deputy.legislature_memberships.includes(:legislature).map(&:legislature)
    sat_in |= Legislature.all.select { |l| periods.any? { |p|
 p.started_on <= l.ends_on && (p.ended_on || today) >= l.starts_on } }
    first_period = periods.map(&:started_on).min
    first_term = sat_in.min_by(&:starts_on)

    Service.new(days: periods.sum { |p|
 p.days(today: today) }, since: [ first_term&.starts_on, first_period ].compact.min,
                terms: sat_in.size, days_complete: first_term.nil? || first_period <= first_term.ends_on)
  end

  # Quota spending in the current legislature, and over every month we know the deputy served.
  def spending
    return if periods.empty?

    fetched = deputy.expense_months.fetched.pluck(:year, :month, :total_cents).to_h { |y, m, cents|
 [ [ y, m ], cents ] }
    all = ExpensePlan.months_for(deputy, today: today)
    here = all.select { |y, m| in_legislature?(Date.new(y, m, 1)..Date.new(y, m, 1).end_of_month) }

    Spending.new(
      legislature_cents: fetched.values_at(*here).compact.sum, total_cents: fetched.values_at(*all).compact.sum,
      months_done: here.count { |key| fetched.key?(key) }, months_expected: here.size,
      all_done: all.count { |key| fetched.key?(key) }, all_expected: all.size
    )
  end

  # nil until the deputy's list of bills has been fetched.
  def bills
    return unless deputy.propositions_fetched_at

    all = deputy.propositions.projects
    here = legislature ? all.presented_between(legislature.period) : all.none
    Bills.new(
      proposed: here.count, proposed_total: all.count,
      approved: here.approved.count, approved_total: all.approved.count,
      became_law: here.became_law.count, awaiting_senate: here.awaiting_senate.count,
      unchecked: here.where(status_fetched_at: nil).count, unchecked_total: all.where(status_fetched_at: nil).count
    )
  end

  private

  def periods = @periods ||= deputy.office_periods.order(:started_on).to_a

  def in_legislature?(dates)
    legislature.present? && dates.first <= legislature.ends_on && dates.last >= legislature.starts_on
  end
end
