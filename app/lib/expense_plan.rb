# Which (deputy, month) pairs still need their spending fetched, newest month first, so the
# current legislature is complete long before the older history. A month counts when the
# deputy was in office in it (OfficePeriod). Past months are fetched once; the last few are
# refreshed weekly, since late documents and corrections keep arriving.
class ExpensePlan
  # The cota parlamentar data starts in 2009.
  EARLIEST_YEAR = 2009
  RECENT_MONTHS = 3
  REFRESH_AFTER = 7.days

  Item = Data.define(:deputy, :year, :month)

  def self.call(limit:, today: Date.current) = new(today).call(limit)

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

  def call(limit)
    items = []
    month = @today.beginning_of_month
    while month.year >= EARLIEST_YEAR && items.size < limit
      deputies_for(month).limit(limit - items.size).each do |deputy|
        items << Item.new(deputy, month.year, month.month)
      end
      month = month.prev_month
    end
    items
  end

  private

  def deputies_for(month)
    recent = month >= @today.beginning_of_month.advance(months: -(RECENT_MONTHS - 1))
    fresh = recent ? "em.fetched_at > :stale" : "em.fetched_at IS NOT NULL"

    Deputy.where(<<~SQL.squish, first: month, last: month.end_of_month).where(<<~SQL.squish, year: month.year, month: month.month, stale: REFRESH_AFTER.ago, claimed: 1.hour.ago).order(:id)
      EXISTS (SELECT 1 FROM office_periods op WHERE op.deputy_id = deputies.id
              AND op.started_on <= :last AND (op.ended_on IS NULL OR op.ended_on >= :first))
    SQL
      NOT EXISTS (SELECT 1 FROM expense_months em WHERE em.deputy_id = deputies.id
                  AND em.year = :year AND em.month = :month AND (#{fresh} OR em.requested_at > :claimed))
    SQL
  end
end
