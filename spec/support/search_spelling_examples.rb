# The examples both search paths (Elasticsearch and the Postgres fallback) must satisfy, so they cannot drift apart.
# The including group provides `results_for(query, **filters)` and `suggestions_for(query)`, both returning names.
RSpec.shared_examples "tolerant deputy search" do
  let(:sp) { create(:state, abbreviation: "SP", name: "São Paulo") }
  let(:pt) { create(:party, identifier: "PT", name: "Partido dos Trabalhadores") }
  let(:pl) { create(:party, identifier: "PL", name: "Partido Liberal") }

  before do
    create(:deputy, name: "Nikolas Ferreira", party: pl, state: sp)
    create(:deputy, name: "Natália Bonavides", party: pt, state: sp)
    create(:deputy, name: "Nataliel Exemplo", party: pt, state: sp)
    create(:deputy, name: "Thiago de Souza", party: pt, state: sp)
    create(:deputy, name: "Wellington Exemplo", party: pl, state: sp)
    create(:deputy, name: "Maria Silva", party: pl, state: sp)
    make_searchable
  end

  {
    "Nicolas" => "Nikolas Ferreira", "nicolas ferreira" => "Nikolas Ferreira", "Nata" => "Natália Bonavides",
    "natalia" => "Natália Bonavides", "Tiago Sousa" => "Thiago de Souza",
    "Welington" => "Wellington Exemplo", "nicolas PL" => "Nikolas Ferreira"
  }.each do |query, name|
    it "finds #{name} for #{query.inspect}, in results and suggestions" do
      expect(results_for(query)).to include(name)
      expect(suggestions_for(query)).to include(name)
    end
  end

  it "forgives a one-letter typo when nothing else matches" do
    expect(results_for("Bonavudes")).to eq([ "Natália Bonavides" ])
    expect(suggestions_for("Marja Silva")).to eq([ "Maria Silva" ])
  end

  it "forgives a letter missing, extra or swapped with the next" do
    [ "Bonavdes", "Bonavviides", "Bonaivdes" ].each do |typo|
      expect(results_for(typo)).to eq([ "Natália Bonavides" ]), typo
    end
  end

  it "does not take a name that only shares its first letters for a typo" do
    create(:deputy, name: "Ana Martins", state: sp)
    make_searchable

    expect(results_for("Marja")).to eq([ "Maria Silva" ])
  end

  it "ranks those in office first among equally good matches" do
    create(:deputy, :former, name: "Ana Zeta Antiga", state: sp)
    create(:deputy, name: "Ana Zeta Atual", state: sp)
    make_searchable

    [ results_for("Ana Zeta"), suggestions_for("Ana Zeta") ].each do |names|
      expect(names).to eq([ "Ana Zeta Atual", "Ana Zeta Antiga" ])
    end
  end

  it "does not add typo matches to a query that already matches" do
    expect(results_for("Natalia")).to eq([ "Natália Bonavides" ])
  end

  it "keeps party identifiers strict" do
    expect(results_for("PL")).to contain_exactly("Nikolas Ferreira", "Wellington Exemplo", "Maria Silva")
    expect(suggestions_for("PT")).to contain_exactly("Natália Bonavides", "Nataliel Exemplo", "Thiago de Souza")
  end

  it "does not guess for very short queries" do
    expect(results_for("mz")).to be_empty
    expect(suggestions_for("nic")).to eq([ "Nikolas Ferreira" ])
    expect(suggestions_for("xyz")).to be_empty
  end

  it "returns nothing for an unrelated name" do
    expect(results_for("Roberto")).to be_empty
    expect(suggestions_for("Roberto")).to be_empty
  end

  it "puts exact and prefix matches before spelling variants" do
    create(:deputy, name: "Luiz Exemplo", state: sp)
    create(:deputy, name: "Luis Zeta", state: sp)
    make_searchable

    expect(results_for("luis")).to eq([ "Luis Zeta", "Luiz Exemplo" ])
    expect(suggestions_for("luiz")).to eq([ "Luiz Exemplo", "Luis Zeta" ])
  end

  it "applies the filters to tolerant matches too" do
    expect(results_for("nicolas", state: "SP", party: "PL")).to eq([ "Nikolas Ferreira" ])
    expect(results_for("nicolas", party: "PT")).to be_empty
  end

  it "paginates across exact matches and variants" do
    create(:deputy, name: "Luiz Exemplo", state: sp)
    create(:deputy, name: "Luis Zeta", state: sp)
    make_searchable
    stub_const("DeputySearch::PER_PAGE", 1)

    pages = [ 1, 2 ].map { |page| DeputySearch.new(query: "luis", page: page).results }

    expect(pages.map(&:total)).to eq([ 2, 2 ])
    expect(pages.flat_map(&:deputies).map(&:name)).to eq([ "Luis Zeta", "Luiz Exemplo" ])
  end

  it "survives punctuation and pattern characters" do
    [ "%", "_", "(", "a|b", "\\", "'; --", "???" ].each do |query|
      expect { results_for(query) && suggestions_for(query) }.not_to raise_error
    end
    expect(results_for("%")).to be_empty
  end
end
