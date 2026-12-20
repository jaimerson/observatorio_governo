# The numbers on a deputy's page, computed from what we have imported so far. The history
# arrives slowly (see ScheduleStatsFetchesJob), so every figure says how much of it is in.
# A nil result means "nothing fetched yet"; the `*_complete?` predicates mean nothing is missing.
class DeputyStats
  Service = Data.define(:days, :since, :terms)

  Spending = Data.define(:legislature_cents, :total_cents, :months_done, :months_expected, :all_done, :all_expected) do
    def complete? = months_done == months_expected
    def total_complete? = all_done == all_expected
  end

  # Bills authored or co-authored. `unchecked*` are bills whose status we don't know yet.
  Bills = Data.define(:proposed, :proposed_total, :approved, :approved_total, :unchecked, :unchecked_total) do
    def approved_complete? = unchecked.zero?
    def approved_total_complete? = unchecked_total.zero?
  end

  attr_reader :deputy, :today

  def initialize(deputy, today: Date.current)
    @deputy = deputy
    @today = today
  end

  def legislature = @legislature ||= Legislature.current(today)

  # Time in office over every mandate, or nil until the history has been fetched.
  def service
    return if periods.empty?

    terms = Legislature.all.count do |l|
      periods.any? { |p| p.started_on <= l.ends_on && (p.ended_on || today) >= l.starts_on }
    end
    Service.new(days: periods.sum { |p| p.days(today: today) }, since: periods.map(&:started_on).min, terms: terms)
  end

  # Quota spending in the current legislature, and over every month we know the deputy served.
  def spending
    return if periods.empty?

    fetched = deputy.expense_months.fetched.pluck(:year, :month, :total_cents).to_h { |y, m, cents| [ [ y, m ], cents ] }
    all = ExpensePlan.months_in_office(periods, today: today)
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
      approved: here.became_law.count, approved_total: all.became_law.count,
      unchecked: here.where(status_fetched_at: nil).count, unchecked_total: all.where(status_fetched_at: nil).count
    )
  end

  private

  def periods = @periods ||= deputy.office_periods.order(:started_on).to_a

  def in_legislature?(dates) = legislature.present? && dates.first <= legislature.ends_on && dates.last >= legislature.starts_on
end
