# The geometry of the declared-assets chart (an SVG drawn by the view): one point per election the deputy declared
# assets in, left to right by year, so the gaps between elections show. Plain Ruby so the arithmetic can be tested.
class AssetsChart
  WIDTH = 960
  HEIGHT = 300
  LEFT = 100
  RIGHT = 28
  TOP = 20
  BOTTOM = 40
  Y_TICKS = 4

  Point = Data.define(:year, :x, :y, :cents, :selected)
  Tick = Data.define(:position, :text)
  YTick = Data.define(:y, :cents)

  attr_reader :points

  # declarations: Candidacy records with their assets total; selected: the one being looked at, if any.
  def initialize(declarations, selected: nil)
    sorted = declarations.sort_by(&:election_year)
    @first = sorted.first&.election_year
    @last = sorted.last&.election_year
    totals = sorted.map(&:assets_total_cents)
    @low = [ totals.min.to_i, 0 ].min
    @high = nice_ceiling([ totals.max.to_i, 1 ].max)
    @points = sorted.map do |d|
      Point.new(year: d.election_year, x: x_for(d.election_year), y: y_for(d.assets_total_cents),
                cents: d.assets_total_cents, selected: d.equal?(selected) || d == selected)
    end
  end

  def width = WIDTH
  def height = HEIGHT
  def plot_left = LEFT
  def plot_right = WIDTH - RIGHT
  def plot_bottom = HEIGHT - BOTTOM
  def empty? = points.empty?

  # "M x y L x y ..." through the points in date order.
  def path = points.each_with_index.map { |p, i| "#{i.zero? ? 'M' : 'L'} #{p.x.round(1)} #{p.y.round(1)}" }.join(" ")

  def y_ticks
    (0..Y_TICKS).map do |i|
      cents = @low + (@high - @low) * i / Y_TICKS
      YTick.new(y: y_for(cents), cents: cents)
    end
  end

  # A label under every election we have a point for.
  def x_ticks = points.map { |p| Tick.new(position: p.x, text: p.year.to_s) }

  private

  def x_for(year)
    return (LEFT + WIDTH - RIGHT) / 2.0 if @first == @last

    LEFT + (year - @first).to_f / (@last - @first) * (WIDTH - LEFT - RIGHT)
  end

  def y_for(cents) = TOP + (1 - (cents - @low).to_f / (@high - @low)) * (HEIGHT - TOP - BOTTOM)

  # Rounds up to 1, 2, 2.5 or 5 times a power of ten, so the axis has tidy numbers.
  def nice_ceiling(value)
    magnitude = 10**Math.log10(value).floor
    [ 1, 2, 2.5, 5, 10 ].map { |m| (m * magnitude).ceil }.find { |c| c >= value }
  end
end
