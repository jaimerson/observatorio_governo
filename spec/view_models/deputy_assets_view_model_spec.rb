require "rails_helper"

RSpec.describe DeputyAssetsViewModel do
  let(:deputy) { create(:deputy) }

  def declare(year, assets, **attributes)
    create(:candidacy, deputy: deputy, election_year: year, assets_total_cents: assets.sum { |_, cents| cents }, assets_count: assets.size,
                       **attributes).tap do |candidacy|
      assets.each_with_index { |(type, cents), i| create(:declared_asset, candidacy: candidacy, order_number: i + 1, type_name: type, value_cents: cents) }
    end
  end

  it "has the elections the deputy declared assets in, newest first, and the latest is the default" do
    declare(2018, [ [ "Casa", 100 ] ])
    declare(2022, [ [ "Casa", 300 ] ])
    create(:candidacy, deputy: deputy, election_year: 2014, assets_total_cents: nil) # assets not imported yet

    vm = described_class.new(deputy)

    expect(vm.declarations.map(&:election_year)).to eq([ 2022, 2018 ])
    expect(vm.declaration.election_year).to eq(2022)
    expect(vm.latest.election_year).to eq(2022)
    expect(vm).not_to be_empty
  end

  it "shows the election asked for, and 404s for one without a declaration" do
    declare(2018, [ [ "Casa", 100 ] ])
    declare(2022, [ [ "Casa", 300 ] ])

    expect(described_class.new(deputy, { ano: "2018" }).declaration.election_year).to eq(2018)
    expect { described_class.new(deputy, { ano: "2010" }).declaration }.to raise_error(ActiveRecord::RecordNotFound)
  end

  it "lists the lines most valuable first, and totals them by type" do
    declare(2022, [ [ "Casa", 100 ], [ "Terreno", 900 ], [ "Casa", 50 ] ])

    vm = described_class.new(deputy)

    expect(vm.assets.map(&:value_cents)).to eq([ 900, 100, 50 ])
    expect(vm.by_type.map { |t| [ t.name, t.count, t.cents ] }).to eq([ [ "Terreno", 1, 900 ], [ "Casa", 2, 150 ] ])
  end

  it "marks the election being looked at on the chart only when a year was asked for" do
    declare(2018, [ [ "Casa", 100 ] ])
    declare(2022, [ [ "Casa", 300 ] ])

    expect(described_class.new(deputy).chart.points.map(&:selected)).to eq([ false, false ])
    expect(described_class.new(deputy, { ano: "2018" }).chart.points.map(&:selected)).to eq([ true, false ])
  end

  it "writes the candidacy line from what the TSE gave, with no dangling separators" do
    vm = described_class.new(deputy)

    expect(vm.candidacy_line(build(:candidacy, office: "DEPUTADO FEDERAL", party_identifier: "PSD", state_abbreviation: "SP")))
      .to eq("Deputado federal · PSD-SP")
    expect(vm.candidacy_line(build(:candidacy, office: "DEPUTADO FEDERAL", party_identifier: nil, state_abbreviation: "SP")))
      .to eq("Deputado federal · SP")
    expect(vm.candidacy_line(build(:candidacy, office: nil, party_identifier: "PSD", state_abbreviation: "SP"))).to eq("PSD-SP")
  end

  it "is empty for a deputy without declarations" do
    vm = described_class.new(deputy)

    expect(vm).to be_empty
    expect(vm.chart).to be_empty
  end
end
