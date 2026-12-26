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
    it "returns prefix matches, capped, tolerating a typo only when there are none" do
      expect(described_class.suggest("mari").map(&:name)).to contain_exactly("Maria Silva", "Marina Souza", "Silvana Maria")
      expect(described_class.suggest("Marja").map(&:name)).to contain_exactly("Maria Silva", "Silvana Maria")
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

RSpec.describe DeputySearch, "spelling tolerance with Elasticsearch", :search do
  def make_searchable = refresh_search_index
  def results_for(query, **filters) = described_class.new(query: query, **filters).results.deputies.map(&:name)
  def suggestions_for(query) = described_class.suggest(query).map(&:name)

  it_behaves_like "tolerant deputy search"
end

RSpec.describe DeputySearch, "spelling tolerance with the Postgres fallback" do
  before do
    allow(Deputy).to receive(:search).and_raise(Faraday::ConnectionFailed.new("down"))
    allow(IssueReporter).to receive(:warn)
  end

  def make_searchable = nil
  def results_for(query, **filters) = described_class.new(query: query, **filters).results.deputies.map(&:name)
  def suggestions_for(query) = described_class.suggest(query).map(&:name)

  it_behaves_like "tolerant deputy search"

  # pg_trgm compares trigrams rather than edit distance: two swapped letters break more of them, so where
  # Elasticsearch counts a swap as one edit, the fallback does not find the name.
  it "does not forgive swapped letters, unlike Elasticsearch" do
    create(:deputy, name: "Natália Bonavides")

    expect(results_for("Bonaivdes")).to be_empty
  end
end
