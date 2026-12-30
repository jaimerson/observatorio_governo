require "rails_helper"

# Entries in the shape of GET /deputados/{id}/historico.
RSpec.describe PartyMembershipImporter do
  let(:deputy) { create(:deputy) }

  before do
    create(:legislature, external_id: 56, starts_on: Date.new(2019, 2, 1), ends_on: Date.new(2023, 1, 31))
    create(:legislature, external_id: 57, starts_on: Date.new(2023, 2, 1), ends_on: Date.new(2027, 1, 31))
  end

  def entry(legislature, at, party, id = 36_000, situation: "Exercício")
    { "idLegislatura" => legislature, "dataHora" => at, "siglaPartido" => party, "situacao" => situation,
      "uriPartido" => "https://dadosabertos.camara.leg.br/api/v2/partidos/#{id}" }
  end

  def stored = PartyMembership.order(:started_on).pluck(:party_identifier, :started_on, :ended_on)

  it "holds each party until the next change, never past its legislature" do
    body = { "dados" => [
      entry(56, "2019-02-01T11:45", "PHS", 1),
      entry(56, "2019-02-26T17:28", "PR", 2),
      entry(56, "2019-02-26T18:00", "PL", 3), # changed again the same day
      entry(56, "2022-11-11T00:00", "PL", 3),
      entry(57, "2023-02-01T12:05", "PSC", 4)
    ] }

    2.times { described_class.history(deputy, body) }

    expect(stored).to eq([
      [ "PHS", Date.new(2019, 2, 1), Date.new(2019, 2, 25) ],
      [ "PL", Date.new(2019, 2, 26), Date.new(2023, 1, 31) ],
      [ "PSC", Date.new(2023, 2, 1), Date.new(2027, 1, 31) ]
    ])
    expect(PartyMembership.order(:started_on).pluck(:party_external_id)).to eq([ 1, 3, 4 ])
  end

  it "takes the later of two entries of the same instant, in the order the API lists them" do
    tied = Array.new(20) { |i| entry(57, "2023-02-01T12:00", "P#{i}", i) }

    described_class.history(deputy, "dados" => tied)

    expect(stored.map(&:first)).to eq([ "P19" ])
  end

  it "leaves unknown what only the entries dated outside their legislature would cover" do
    body = { "dados" => [
      entry(56, "2023-02-01T00:00", "PSC", situation: nil), # "party at the start of the legislature", dated later
      entry(57, "2024-03-10T10:00", "PL")
    ] }

    described_class.history(deputy, body)

    expect(stored).to eq([ [ "PL", Date.new(2024, 3, 10), Date.new(2027, 1, 31) ] ])
    expect(PartyMembership.on(Date.new(2023, 6, 1))).to be_empty
  end

  it "is stored by the history import, from the same response" do
    OfficePeriodImporter.history(deputy, "dados" => [ entry(57, "2023-02-01T12:05", "PL") ])

    expect(deputy.party_memberships.sole.party_identifier).to eq("PL")
    expect(deputy.office_periods.count).to eq(1)
  end
end
