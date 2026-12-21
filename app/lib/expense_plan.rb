# Which (deputy, month) pairs still need their spending fetched, newest month first. A month
# counts when the deputy was in office in it (OfficePeriod). Two windows, split at the start
# of the current legislature:
#   :current  the current legislature, fetched for everyone by the daily chain (StatsChain)
#   :history  everything before it (back to 2009), fetched one deputy at a time (FetchDeputyBackfillJob)
# Past months are fetched once; the last few are refreshed weekly, since late documents and
# corrections keep arriving.
class ExpensePlan
  # The cota parlamentar data starts in 2009.
  EARLIEST_YEAR = 2009
  RECENT_MONTHS = 3
  REFRESH_AFTER = 7.days
  # A month the API could not answer (see FetchExpensesJob) is left alone this long, so one bad
  # month does not hold up the rest of the deputy's months, or get hammered.
  RETRY_FAILED_AFTER = 6.hours

  Item = Data.define(:deputy, :year, :month)

  # The next month still to fetch for one deputy, or nil (for the chains, which do one deputy at a time).
  def self.next_for(deputy, window:, today: Date.current) = new(today).next_for(deputy, window)

  # The first day of the month the current legislature started in (or four years back without one).
  def self.boundary(today = Date.current)
    (Legislature.current(today)&.starts_on || today << 48).beginning_of_month
  end

  # Every month in which the deputy was in office, as [year, month] pairs up to `today`.
  def self.months_in_office(periods, today: Date.current)
    periods.flat_map do |period|
      first = period.started_on.beginning_of_month
      last = [ period.ended_on || today, today ].min.beginning_of_month
      (first..last).select { |date| date.day == 1 }.map { |date| [ date.year, date.month ] }
    end.uniq.select { |year, _| year >= EARLIEST_YEAR }
  end

  def initialize(today)
    @today = today
  end

  def next_for(deputy, window)
    wanted = months(window).map { |month| [ month.year, month.month ] }
    in_office = self.class.months_in_office(deputy.office_periods.to_a, today: @today) & wanted
    rows = deputy.expense_months.pluck(:year, :month, :fetched_at, :failed_at)
    fetched = rows.to_h { |year, month, at, _| [ [ year, month ], at ] }
    failed = rows.to_h { |year, month, _, at| [ [ year, month ], at ] }

    year, month = in_office.sort.reverse.find do |key|
      !fresh?(Date.new(*key, 1), fetched[key]) && !(failed[key] && failed[key] > RETRY_FAILED_AFTER.ago)
    end
    Item.new(deputy, year, month) if year
  end

  private

  # First days of the months in the window, newest first.
  def months(window)
    boundary = self.class.boundary(@today)
    top, bottom = window == :current ? [ @today.beginning_of_month, boundary ] : [ boundary.prev_month, Date.new(EARLIEST_YEAR, 1, 1) ]
    return [] if top < bottom

    (bottom..top).select { |date| date.day == 1 }.reverse
  end

  def recent?(month) = month >= @today.beginning_of_month.advance(months: -(RECENT_MONTHS - 1))

  def fresh?(month, fetched_at) = fetched_at.present? && (!recent?(month) || fetched_at > REFRESH_AFTER.ago)
end
