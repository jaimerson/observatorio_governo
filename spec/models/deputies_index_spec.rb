require "rails_helper"

RSpec.describe DeputiesIndex do
  it "builds the search from the whitelisted params and exposes what the page needs" do
    create(:state, abbreviation: "SP", name: "São Paulo")
    create(:party, identifier: "PT")
    create(:deputy, name: "Maria Silva", party: Party.first, state: State.first)

    index = described_class.new(ActionController::Parameters.new(q: "maria", uf: "sp", partido: "PT", pagina: "1").permit!)

    expect(index).to have_attributes(query: "maria", state: "SP", party: "PT")
    expect(index.to_params).to eq(q: "maria", uf: "SP", partido: "PT")
    expect(index.page.deputies.map(&:name)).to eq([ "Maria Silva" ])
    expect(index.states.map(&:abbreviation)).to eq([ "SP" ])
    expect(index.parties.map(&:identifier)).to eq([ "PT" ])
  end

  it "copes with no params at all" do
    index = described_class.new(ActionController::Parameters.new.permit!)

    expect(index.query).to eq("")
    expect(index.page.total).to eq(0)
  end
end
