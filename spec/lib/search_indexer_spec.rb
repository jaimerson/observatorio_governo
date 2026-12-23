require "rails_helper"

RSpec.describe SearchIndexer, :search do
  it "builds the index behind an alias when it is missing" do
    Deputy.search_index.delete if Deputy.search_index.exists?

    described_class.rebuild

    expect(Deputy.search_index.alias_exists?).to be true
  end

  it "replaces an index Elasticsearch auto-created without an alias" do
    Deputy.search_index.delete if Deputy.search_index.exists?
    Searchkick.client.indices.create(index: Deputy.search_index.name)
    expect(Deputy.search_index.alias_exists?).to be false

    described_class.rebuild

    expect(Deputy.search_index.alias_exists?).to be true
  end

  it "indexes what is in the database, including rows written without callbacks" do
    create(:deputy, name: "Maria Silva")
    Deputy.search_index.delete if Deputy.search_index.exists?

    described_class.rebuild

    expect(Deputy.search("maria", fields: %w[name]).map(&:name)).to eq [ "Maria Silva" ]
  end

  it "reports instead of raising when Elasticsearch is unreachable" do
    allow(Deputy).to receive(:reindex).and_raise(Faraday::ConnectionFailed, "down")
    allow(IssueReporter).to receive(:warn)

    expect { described_class.rebuild }.not_to raise_error
    expect(IssueReporter).to have_received(:warn).with(/search index/, anything)
  end
end
