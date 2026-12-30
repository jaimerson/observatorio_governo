# Which (deputy, month) pairs still need their spending fetched, newest month first. A month
# counts when the deputy was in office in it (OfficePeriod). Two windows, split at the start
# of the current month:
#   :current  this month, fetched for everyone by the daily chain (StatsChain)
#   :history  every month before it, back to 2009, a batch at a time (see StatsChain::BATCH_MONTHS);
#             `floor` stops a batch at its oldest month
# Past months are fetched once; the current one is refreshed weekly, since late documents and
# corrections keep arriving.
class ExpensePlan
  # The cota parlamentar data starts in 2009.
  EARLIEST_YEAR = 2009
  EARLIEST_DATE = Date.new(EARLIEST_YEAR, 1, 1)
  RECENT_MONTHS = 1
  REFRESH_AFTER = 7.days
  # A month the API could not answer (see FetchExpensesJob) is left alone this long, so one bad
  # month does not hold up the rest of the deputy's months, or get hammered.
  RETRY_FAILED_AFTER = 6.hours

  Item = Data.define(:deputy, :year, :month)

  # The next month still to fetch for one deputy, or nil (for the chains, which do one deputy at a time).
  def self.next_for(deputy, window:, floor: nil, today: Date.current) = new(today).next_for(deputy, window, floor)

  # Every month still to fetch for the deputy in a window, newest first, as [year, month] pairs.
  def self.pending_months(deputy, window:, floor: nil, today: Date.current) = new(today).pending(deputy, window, floor)

  # Every month in which the deputy was in office, as [year, month] pairs up to `today`.
  def self.months_in_office(periods, today: Date.current)
    periods.flat_map do |period|
      first = period.started_on.beginning_of_month
      last = [ period.ended_on || today, today ].min.beginning_of_month
      (first..last).select { |date| date.day == 1 }.map { |date| [ date.year, date.month ] }
    end.uniq.select { |year, _| year >= EARLIEST_YEAR }
  end

  # The months the deputy sat in, as [year, month] pairs up to `today`: the stretches of his own
  # history (OfficePeriod) plus the whole of every legislature he is a member of from before that
  # history starts (it leaves out older mandates, so we look for those months and let the API say
  # there was nothing).
  def self.months_for(deputy, today: Date.current)
    periods = deputy.office_periods.to_a
    months = months_in_office(periods, today: today)
    first = periods.map(&:started_on).min

    deputy.legislature_memberships.includes(:legislature).map(&:legislature).each do |legislature|
      from = [ legislature.starts_on, EARLIEST_DATE ].max.beginning_of_month
      to = [ legislature.ends_on, first&.prev_day, today ].compact.min
      months.concat((from..to).select { |date| date.day == 1 }.map { |date| [ date.year, date.month ] }) if from <= to
    end
    months.uniq
  end

  def initialize(today)
    @today = today
  end

  def next_for(deputy, window, floor = nil)
    key = pending(deputy, window, floor).first
    Item.new(deputy, *key) if key
  end

  # Every month still to fetch, newest first: [[year, month], ...].
  def pending(deputy, window, floor = nil)
    wanted = months(window, floor).map { |month| [ month.year, month.month ] }
    in_office = self.class.months_for(deputy, today: @today) & wanted
    rows = deputy.expense_months.pluck(:year, :month, :fetched_at, :failed_at, :failures)
    given_up = rows.select { |*, failed_at, failures| failed_at && failures >= ExpenseMonth::GIVE_UP_AFTER }
    given_up = [] if deputy.active?
    fetched = rows.to_h { |year, month, at| [ [ year, month ], at ] }
    failed = rows.to_h { |year, month, _, at| [ [ year, month ], at ] }
    in_office -= given_up.map { |year, month| [ year, month ] }

    in_office.sort.reverse.reject do |key|
      fresh?(Date.new(*key, 1), fetched[key]) || (failed[key] && failed[key] > RETRY_FAILED_AFTER.ago)
    end
  end

  private

  # First days of the months in the window, newest first (history: down to `floor`, or to 2009).
  def months(window, floor)
    this_month = @today.beginning_of_month
    return [ this_month ] if window == :current

    bottom = [ floor, Date.new(EARLIEST_YEAR, 1, 1) ].compact.max
    top = this_month.prev_month
    return [] if top < bottom

    (bottom..top).select { |date| date.day == 1 }.reverse
  end

  def recent?(month) = month >= @today.beginning_of_month.advance(months: -(RECENT_MONTHS - 1))

  def fresh?(month, fetched_at) = fetched_at.present? && (!recent?(month) || fetched_at > REFRESH_AFTER.ago)
end
