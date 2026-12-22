# The geometry of the monthly spending line chart (an SVG drawn by the view), so the
# arithmetic is plain Ruby and testable. One point per fetched month; the x axis is the
# calendar, so months we haven't loaded yet show as gaps, not as squeezed-together points.
class ExpenseChart
  WIDTH = 960
  HEIGHT = 320
  LEFT = 84
  RIGHT = 20
  TOP = 20
  BOTTOM = 44
  Y_TICKS = 4
  MAX_X_LABELS = 10

  Point = Data.define(:year, :month, :x, :y, :cents, :selected) do
    def label = format("%02d-%d", month, year)
  end
  Tick = Data.define(:position, :text)
  YTick = Data.define(:y, :cents)

  attr_reader :points

  # months: fetched ExpenseMonth records; selected: the one shown in the table.
  def initialize(months, selected: nil)
    sorted = months.sort_by { |m| [ m.year, m.month ] }
    @first = index_of(sorted.first) if sorted.any?
    @last = index_of(sorted.last) if sorted.any?
    @low = [ sorted.map(&:total_cents).min.to_i, 0 ].min
    @high = nice_ceiling([ sorted.map(&:total_cents).max.to_i, 1 ].max)
    @points = sorted.map do |m|
      Point.new(year: m.year, month: m.month, x: x_for(index_of(m)), y: y_for(m.total_cents), cents: m.total_cents,
                selected: m.equal?(selected) || m == selected)
    end
  end

  def width = WIDTH
  def height = HEIGHT
  def plot_bottom = HEIGHT - BOTTOM
  def plot_left = LEFT
  def plot_right = WIDTH - RIGHT
  def empty? = points.empty?

  # "M x y L x y ..." through the points in date order.
  def path = points.each_with_index.map { |p, i| "#{i.zero? ? 'M' : 'L'} #{p.x.round(1)} #{p.y.round(1)}" }.join(" ")

  def y_ticks
    (0..Y_TICKS).map do |i|
      cents = @low + (@high - @low) * i / Y_TICKS
      YTick.new(y: y_for(cents), cents: cents)
    end
  end

  # "MM-YYYY" labels under the axis: every month when there are few, else evenly spaced.
  def x_ticks
    return [] if empty?

    span = @last - @first + 1
    step = (span.to_f / MAX_X_LABELS).ceil
    (@first..@last).step(step).map do |index|
      year, month = (index - 1).divmod(12)
      Tick.new(position: x_for(index), text: format("%02d-%d", month + 1, year))
    end
  end

  private

  def index_of(month) = month.year * 12 + month.month

  def x_for(index)
    return (LEFT + WIDTH - RIGHT) / 2.0 if @first == @last

    LEFT + (index - @first).to_f / (@last - @first) * (WIDTH - LEFT - RIGHT)
  end

  def y_for(cents) = TOP + (1 - (cents - @low).to_f / (@high - @low)) * (HEIGHT - TOP - BOTTOM)

  # Rounds up to 1, 2, 2.5 or 5 times a power of ten, so the axis has tidy numbers.
  def nice_ceiling(value)
    magnitude = 10**Math.log10(value).floor
    [ 1, 2, 2.5, 5, 10 ].map { |m| (m * magnitude).ceil }.find { |c| c >= value }
  end
end
