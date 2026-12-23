require "rails_helper"

RSpec.describe VotingImporter do
  it "is idempotent and keeps what it already knew about a voting" do
    body = { "dados" => [ { "id" => "1-1", "data" => "2026-03-10", "dataHoraRegistro" => "2026-03-10T15:00:00",
                            "siglaOrgao" => "PLEN", "descricao" => "Aprovado.", "aprovacao" => 1 } ] }
    described_class.listing(body)
    Voting.first.update_columns(votes_fetched_at: Time.current)
    described_class.listing(body)

    expect(Voting.count).to eq(1)
    expect(Voting.first).to have_attributes(approved: true, body_code: "PLEN", votes_fetched_at: be_present)
  end

  it "skips entries without a registration time" do
    expect(described_class.listing("dados" => [ { "id" => "1-1", "data" => "2026-03-10" } ])).to eq([])
  end

  it "refuses an id that is not the API's shape" do
    expect(build(:voting, external_id: "../../x")).not_to be_valid
  end

  it "keeps one vote per deputy and voting" do
    deputy = create(:deputy)
    voting = create(:voting)
    body = { "dados" => [ { "tipoVoto" => "Sim", "deputado_" => { "id" => deputy.external_id } },
                          { "tipoVoto" => "Não", "deputado_" => { "id" => deputy.external_id } } ] }

    described_class.votes(voting, body)

    expect(Vote.where(voting: voting).count).to eq(1)
  end
end
