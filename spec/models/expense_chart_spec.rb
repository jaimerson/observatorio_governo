require "rails_helper"

RSpec.describe ExpenseChart do
  def month(year, month, cents) = build(:expense_month, year: year, month: month, total_cents: cents)

  let(:months) { [ month(2026, 3, 40_000_00), month(2026, 1, 10_000_00), month(2026, 2, 20_000_00) ] }
  let(:chart) { described_class.new(months, selected: months.first) }

  it "has one point per month, in date order, spread over the calendar" do
    expect(chart.points.map(&:label)).to eq([ "01-2026", "02-2026", "03-2026" ])
    expect(chart.points.first.x).to eq(described_class::LEFT)
    expect(chart.points.last.x).to eq(described_class::WIDTH - described_class::RIGHT)
  end

  it "leaves a gap for months not loaded" do
    gappy = described_class.new([ month(2026, 1, 1_00), month(2026, 4, 1_00) ])
    expect(gappy.points.map(&:x)).to eq([ described_class::LEFT, described_class::WIDTH - described_class::RIGHT ])
    expect(gappy.x_ticks.map(&:text)).to eq([ "01-2026", "02-2026", "03-2026", "04-2026" ])
  end

  it "draws higher amounts higher up (smaller y), from a rounded-up axis" do
    ys = chart.points.map(&:y)
    expect(ys).to eq(ys.sort.reverse)
    expect(chart.y_ticks.map(&:cents)).to eq([ 0, 12_500_00, 25_000_00, 37_500_00, 50_000_00 ])
    expect(chart.y_ticks.first.y).to eq(chart.plot_bottom)
  end

  it "marks the selected month" do
    expect(chart.points.select(&:selected).map(&:label)).to eq([ "03-2026" ])
  end

  it "connects the points with a path" do
    expect(chart.path).to start_with("M ").and include(" L ")
  end

  it "thins the x labels when there are many months" do
    many = (1..48).map { |i| month(2023 + (i - 1) / 12, (i - 1) % 12 + 1, i * 1_000_00) }
    ticks = described_class.new(many).x_ticks

    expect(ticks.size).to be <= described_class::MAX_X_LABELS + 1
    expect(ticks.first.text).to eq("01-2023")
  end

  it "copes with one month, no months and negative totals" do
    expect(described_class.new([ month(2026, 1, 5_00) ]).points.first.x).to be_between(described_class::LEFT, described_class::WIDTH)
    expect(described_class.new([])).to be_empty
    expect(described_class.new([ month(2026, 1, -5_00), month(2026, 2, 5_00) ]).y_ticks.first.cents).to be < 0
  end
end
