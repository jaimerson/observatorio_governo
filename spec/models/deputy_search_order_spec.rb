require "rails_helper"

# The list is in true alphabetical order (case and accents aside, whoever is in office), the same in the search index
# and in the database fallback.
RSpec.describe DeputySearch, "order" do
  before do
    create(:deputy, name: "Zé Último")
    create(:deputy, name: "Átila Acento")
    create(:deputy, :former, name: "ALBERTO CAIXA ALTA")
    create(:deputy, name: "Abílio Primeiro")
  end

  let(:alphabetical) { [ "Abílio Primeiro", "ALBERTO CAIXA ALTA", "Átila Acento", "Zé Último" ] }

  def names(search) = search.results.deputies.map(&:name)

  shared_examples "one order" do
    it "lists by name" do
      expect(names(described_class.new)).to eq(alphabetical)
    end

    it "breaks ties by id, so pages neither repeat nor skip anyone" do
      stub_const("DeputySearch::PER_PAGE", 2)
      twins = create_list(:deputy, 3, name: "Zz Igual")
      refresh_search_index if Deputy.search_index.exists?

      ids = (1..4).flat_map { |page| described_class.new(page: page).results.deputies.map(&:id) }

      expect(ids.last(3)).to eq(twins.map(&:id).sort)
      expect(ids.uniq.size).to eq(7)
    end
  end

  context "with Elasticsearch", :search do
    before { refresh_search_index }

    include_examples "one order"

    it "lists someone who left among the others, filtered or not" do
      expect(names(described_class.new(query: ""))).to eq(alphabetical)
    end
  end

  context "with the database fallback" do
    before { allow(Deputy).to receive(:search).and_raise(Faraday::ConnectionFailed, "down") }

    include_examples "one order"

    it "puts those in office first in a search, then by name" do
      expect(names(described_class.new(query: "a")).last).to eq("ALBERTO CAIXA ALTA")
    end

    it "folds accents in capitals too" do
      create(:deputy, name: "ÉRICO MAIÚSCULO")

      expect(names(described_class.new)).to eq(alphabetical.insert(3, "ÉRICO MAIÚSCULO"))
    end
  end
end
