# Lays out deputies' photos as a loose cloud of circles for the home page hero
# (an SVG drawn behind the title). Circles of varying sizes are scattered at random
# without overlapping; a fresh random sample is drawn on every request, so the cloud
# changes on each refresh. Reads the database only.
class PhotoCloud
  WIDTH = 1200
  HEIGHT = 560
  RADII = [ 30, 38, 46, 56, 68 ].freeze
  GAP = 8
  MAX_TRIES = 60

  Bubble = Struct.new(:deputy, :x, :y, :r, keyword_init: true)

  # A random sample of deputies that have a photo.
  def self.random(count: 36, random: Random.new)
    deputies = Deputy.where.not(photo_url: [ nil, "" ]).order(Arel.sql("RANDOM()")).limit(count).to_a
    new(deputies, random: random)
  end

  def initialize(deputies, random: Random.new)
    @deputies = deputies.select { |deputy| Deputy.http_url(deputy.photo_url) }
    @random = random
  end

  attr_reader :random

  def bubbles
    @bubbles ||= place
  end

  private

  # Biggest first, so the small ones fill the gaps. Deputies that don't fit are skipped.
  def place
    radii = @deputies.map { RADII.sample(random: @random) }.sort.reverse
    @deputies.zip(radii).each_with_object([]) do |(deputy, r), placed|
      spot = find_spot(r, placed) or next
      placed << Bubble.new(deputy: deputy, x: spot[0], y: spot[1], r: r)
    end
  end

  def find_spot(r, placed)
    MAX_TRIES.times do
      x = @random.rand(r.to_f..(WIDTH - r).to_f)
      y = @random.rand(r.to_f..(HEIGHT - r).to_f)
      return [ x.round(1), y.round(1) ] if placed.none? { |b| Math.hypot(b.x - x, b.y - y) < b.r + r + GAP }
    end
    nil
  end
end
