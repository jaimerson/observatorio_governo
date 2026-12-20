require "rails_helper"

RSpec.describe DeputySearch, :search do
  let(:sp) { create(:state, abbreviation: "SP", name: "São Paulo") }
  let(:rj) { create(:state, abbreviation: "RJ", name: "Rio de Janeiro") }
  let(:pt) { create(:party, identifier: "PT", name: "Partido dos Trabalhadores") }
  let(:pl) { create(:party, identifier: "PL", name: "Partido Liberal") }

  def names(search) = search.results.deputies.map(&:name)

  before do
    create(:deputy, name: "Maria Silva", party: pt, state: sp)
    create(:deputy, name: "Marina Souza", party: pl, state: rj)
    create(:deputy, name: "Silvana Maria", party: pl, state: sp)
    create(:deputy, name: "José Pereira", electoral_name: "Zé do Povo", party: pt, state: rj)
    refresh_search_index
  end

  it "matches the start of words, so partial typing works" do
    expect(names(described_class.new(query: "mari"))).to contain_exactly("Maria Silva", "Marina Souza", "Silvana Maria")
  end

  it "ignores accents and case" do
    expect(names(described_class.new(query: "JOSE"))).to eq([ "José Pereira" ])
  end

  it "ranks a name that starts with the query above one that merely contains it" do
    expect(names(described_class.new(query: "maria")).first).to eq("Maria Silva")
  end

  it "searches the electoral name" do
    expect(names(described_class.new(query: "povo"))).to eq([ "José Pereira" ])
  end

  it "searches by party identifier" do
    expect(names(described_class.new(query: "PL"))).to contain_exactly("Marina Souza", "Silvana Maria")
  end

  it "lets a query mix name and party, or name and state" do
    expect(names(described_class.new(query: "maria PT"))).to include("Maria Silva")
    expect(names(described_class.new(query: "maria PT"))).not_to include("Marina Souza")
    expect(names(described_class.new(query: "silvana sp"))).to eq([ "Silvana Maria" ])
  end

  it "filters by state and party, with or without a query" do
    expect(names(described_class.new(state: "rj"))).to contain_exactly("Marina Souza", "José Pereira")
    expect(names(described_class.new(state: "SP", party: "PL"))).to eq([ "Silvana Maria" ])
    expect(names(described_class.new(query: "mari", state: "RJ"))).to eq([ "Marina Souza" ])
  end

  it "lists everyone alphabetically when there is no query" do
    expect(names(described_class.new)).to eq([ "José Pereira", "Maria Silva", "Marina Souza", "Silvana Maria" ])
  end

  it "tolerates a typo only when there are few exact matches" do
    expect(names(described_class.new(query: "Marja Silva"))).to include("Maria Silva")
  end

  it "paginates" do
    stub_const("DeputySearch::PER_PAGE", 2)

    page1 = described_class.new(page: 1).results
    page2 = described_class.new(page: 2).results

    expect([ page1.total, page1.total_pages, page1.deputies.size, page2.deputies.size ]).to eq([ 4, 2, 2, 2 ])
    expect(page1.next_page).to eq(2)
    expect(page2.next_page).to be_nil
  end

  describe ".suggest" do
    it "returns prefix matches without typo tolerance, capped" do
      expect(described_class.suggest("mari").map(&:name)).to contain_exactly("Maria Silva", "Marina Souza", "Silvana Maria")
      expect(described_class.suggest("Marja")).to be_empty
      expect(described_class.suggest("mari", limit: 1).size).to eq(1)
      expect(described_class.suggest("  ")).to eq([])
    end
  end

  it "reflects renamed parties after a reindex" do
    pt.update!(identifier: "PTX")
    Deputy.reindex
    refresh_search_index

    expect(names(described_class.new(query: "PTX"))).to contain_exactly("Maria Silva", "José Pereira")
  end
end
