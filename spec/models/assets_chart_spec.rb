require "rails_helper"

RSpec.describe AssetsChart do
  def declaration(year, cents) = build(:candidacy, election_year: year, assets_total_cents: cents)

  it "has a point per election, spread by year, with the highest total at the top" do
    chart = described_class.new([ declaration(2022, 4_000_00), declaration(2014, 1_000_00), declaration(2018, 2_000_00) ])

    expect(chart.points.map(&:year)).to eq([ 2014, 2018, 2022 ])
    expect(chart.points.map(&:x)).to eq([ 100.0, 100 + (960 - 100 - 28) / 2.0, 960 - 28.0 ])
    expect(chart.points.map(&:y)).to eq(chart.points.map(&:y).sort.reverse)
    expect(chart.points.last.y).to be < chart.points.first.y
    expect(chart.x_ticks.map(&:text)).to eq(%w[2014 2018 2022])
    expect(chart.path).to start_with("M 100.0 ")
  end

  it "draws a lone declaration in the middle, and a zero total on the axis" do
    chart = described_class.new([ declaration(2022, 0) ])

    expect(chart.points.first.x).to eq((100 + 960 - 28) / 2.0)
    expect(chart.points.first.y).to eq(chart.plot_bottom)
  end

  it "has tidy y ticks from zero up to a round number (1, 2, 2.5 or 5 times a power of ten) above the highest total" do
    chart = described_class.new([ declaration(2018, 1_234_567_00), declaration(2022, 3_100_000_00) ])

    expect(chart.y_ticks.map(&:cents)).to eq([ 0, 1_250_000_00, 2_500_000_00, 3_750_000_00, 5_000_000_00 ])
  end

  it "marks the selected election" do
    selected = declaration(2018, 100)
    chart = described_class.new([ declaration(2022, 100), selected ], selected: selected)

    expect(chart.points.map(&:selected)).to eq([ true, false ])
  end

  it "is empty without declarations" do
    expect(described_class.new([])).to be_empty
  end
end
