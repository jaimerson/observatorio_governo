# Which (deputy, month) pairs still need their spending fetched, newest month first. A month
# counts when the deputy was in office in it (OfficePeriod). Two windows, split at the start
# of the current legislature:
#   :current  the current legislature, fetched for everyone by the daily chain (StatsChain)
#   :history  everything before it (back to 2009), trickled in by the backfill job
# Past months are fetched once; the last few are refreshed weekly, since late documents and
# corrections keep arriving.
class ExpensePlan
  # The cota parlamentar data starts in 2009.
  EARLIEST_YEAR = 2009
  RECENT_MONTHS = 3
  REFRESH_AFTER = 7.days

  Item = Data.define(:deputy, :year, :month)

  # Up to `limit` items across all deputies (for the backfill, which queues them in slices).
  def self.call(limit:, window:, today: Date.current) = new(today).call(limit, window)

  # The next month still to fetch for one deputy, or nil (for the chain, which does one deputy at a time).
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

  def call(limit, window)
    items = []
    months(window).each do |month|
      break if items.size >= limit

      deputies_for(month).limit(limit - items.size).each { |deputy| items << Item.new(deputy, month.year, month.month) }
    end
    items
  end

  def next_for(deputy, window)
    wanted = months(window).map { |month| [ month.year, month.month ] }
    in_office = self.class.months_in_office(deputy.office_periods.to_a, today: @today) & wanted
    fetched = deputy.expense_months.pluck(:year, :month, :fetched_at).to_h { |year, month, at| [ [ year, month ], at ] }

    year, month = in_office.sort.reverse.find { |key| !fresh?(Date.new(*key, 1), fetched[key]) }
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

  def deputies_for(month)
    fresh = recent?(month) ? "em.fetched_at > :stale" : "em.fetched_at IS NOT NULL"

    Deputy.where(<<~SQL.squish, first: month, last: month.end_of_month).where(<<~SQL.squish, year: month.year, month: month.month, stale: REFRESH_AFTER.ago, claimed: 1.hour.ago).order(:id)
      EXISTS (SELECT 1 FROM office_periods op WHERE op.deputy_id = deputies.id
              AND op.started_on <= :last AND (op.ended_on IS NULL OR op.ended_on >= :first))
    SQL
      NOT EXISTS (SELECT 1 FROM expense_months em WHERE em.deputy_id = deputies.id
                  AND em.year = :year AND em.month = :month AND (#{fresh} OR em.requested_at > :claimed))
    SQL
  end
end
