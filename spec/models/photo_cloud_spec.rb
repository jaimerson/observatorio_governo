require "rails_helper"

RSpec.describe PhotoCloud do
  def cloud(deputies, seed: 1) = described_class.new(deputies, random: Random.new(seed))

  let(:deputies) { create_list(:deputy, 30) }

  it "places photos inside the canvas without overlapping" do
    bubbles = cloud(deputies).bubbles

    expect(bubbles.size).to be > 15
    bubbles.each do |b|
      expect(b.x - b.r).to be >= 0
      expect(b.x + b.r).to be <= described_class::WIDTH
      expect(b.y - b.r).to be >= 0
      expect(b.y + b.r).to be <= described_class::HEIGHT
    end
    bubbles.combination(2).each do |a, b|
      expect(Math.hypot(a.x - b.x, a.y - b.y)).to be >= a.r + b.r
    end
  end

  it "varies the sizes" do
    expect(cloud(deputies).bubbles.map(&:r).uniq.size).to be > 1
  end

  it "is repeatable for the same random seed and different for another" do
    layout = ->(seed) { cloud(deputies, seed: seed).bubbles.map { |b| [ b.deputy.id, b.x, b.y, b.r ] } }

    expect(layout.(7)).to eq(layout.(7))
    expect(layout.(7)).not_to eq(layout.(8))
  end

  it "never uses a deputy without a safe photo URL" do
    bad = [ create(:deputy, photo_url: "javascript:alert(1)"), create(:deputy, photo_url: nil), create(:deputy, photo_url: "") ]
    good = create(:deputy, photo_url: "https://example.com/a.jpg")

    expect(cloud(bad + [ good ]).bubbles.map(&:deputy)).to eq([ good ])
  end

  it "is empty when there are no deputies" do
    expect(cloud([]).bubbles).to eq([])
  end

  describe ".random" do
    it "draws a different sample of deputies with photos each time" do
      create_list(:deputy, 80)
      create(:deputy, photo_url: nil)

      samples = 3.times.map { described_class.random(count: 20).bubbles.map { |b| b.deputy.id }.sort }

      expect(samples.uniq.size).to be > 1
      expect(described_class.random(count: 20).bubbles.map(&:deputy)).to all(have_attributes(photo_url: be_present))
      expect(described_class.random(count: 5).bubbles.size).to be <= 5
    end
  end
end
