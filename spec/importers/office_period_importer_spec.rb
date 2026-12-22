require "rails_helper"

RSpec.describe OfficePeriodImporter do
  def entry(at, status) = { "dataHora" => at, "situacao" => status }

  it "turns status changes into the stretches the deputy was serving" do
    body = { "dados" => [
      entry("2023-02-01T00:00", nil), # no status: ignored
      entry("2015-02-01T10:00", "Exercício"),
      entry("2015-09-24T16:26", "Exercício"), # party change while serving: same stretch
      entry("2019-01-31T23:59", "FIM_MANDATO"),
      entry("2020-06-17T13:28", "CONVOCADO"), # called up, not serving yet
      entry("2020-06-17T15:08", "Exercício"),
      entry("2020-10-16T00:00", "SUPLENCIA"),
      entry("2023-02-01T12:05", "Exercício")
    ] }

    expect(described_class.periods_from(body["dados"])).to eq(
      [ [ Date.new(2015, 2, 1), Date.new(2019, 1, 31) ], [ Date.new(2020, 6, 17), Date.new(2020, 10, 16) ], [ Date.new(2023, 2, 1), nil ] ]
    )
  end

  it "stores them for the deputy, replacing the old ones, and records when it happened" do
    deputy = create(:deputy)
    create(:office_period, deputy: deputy, started_on: Date.new(1999, 1, 1))

    2.times { described_class.history(deputy, "dados" => [ entry("2023-02-01T12:05", "Exercício") ]) }

    expect(deputy.office_periods.pluck(:started_on, :ended_on)).to eq([ [ Date.new(2023, 2, 1), nil ] ])
    expect(deputy.reload.history_fetched_at).to be_present
  end

  it "ignores entries without a usable date" do
    expect(described_class.periods_from([ entry("lixo", "Exercício"), entry(nil, "Exercício") ])).to eq([])
  end
end
