require "rails_helper"

RSpec.describe ElectionFile do
  it "knows general elections from municipal ones" do
    expect([ 2006, 2010, 2014, 2018, 2022, 2026 ].map { |y| described_class.general_year?(y) }).to all(be(true))
    expect([ 2008, 2012, 2016, 2020, 2024 ].map { |y| described_class.general_year?(y) }).to all(be(false))
  end

  describe ".claim_next" do
    it "hands out general elections first, newest first, candidates before assets, and marks the file started" do
      create(:election_file, election_year: 2024, pending: true)
      create(:election_file, election_year: 2018, pending: true, kind: :assets)
      create(:election_file, election_year: 2018, pending: true, kind: :candidacies)
      create(:election_file, election_year: 2022, pending: true, kind: :assets)
      create(:election_file, election_year: 2026, pending: false)

      order = Array.new(5) { described_class.claim_next&.then { |f| f.update!(pending: false); [ f.election_year, f.kind ] } }

      expect(order).to eq([ [ 2022, "assets" ], [ 2018, "candidacies" ], [ 2018, "assets" ], [ 2024, "candidacies" ], nil ])
    end

    it "does not hand a file that is being imported to a second worker, until the claim runs out" do
      file = create(:election_file, pending: true)

      expect(described_class.claim_next).to eq(file)
      expect(described_class.claim_next).to be_nil
      file.update_columns(started_at: (ElectionFile::CLAIM_FOR + 1.minute).ago)
      expect(described_class.claim_next).to eq(file)
    end
  end

  describe "#stale?" do
    let(:modified) { Time.utc(2026, 12, 1) }

    it "is true for a file never imported" do
      expect(build(:election_file).stale?(nil)).to be(true)
    end

    it "is true for a general election the TSE has updated since, and false if not" do
      file = build(:election_file, election_year: 2022, imported_at: Time.current, remote_modified_at: modified)

      expect(file.stale?(modified + 1.day)).to be(true)
      expect(file.stale?(modified)).to be(false)
      expect(file.stale?(nil)).to be(false)
    end

    it "is false for an imported municipal election however it changed" do
      file = build(:election_file, election_year: 2020, imported_at: Time.current, remote_modified_at: modified)

      expect(file.stale?(modified + 1.year)).to be(false)
      expect(file.stale?(modified, deputies_added_at: file.imported_at - 1.day)).to be(false)
    end

    it "is true for an imported municipal election when a deputy was created after it was read" do
      file = build(:election_file, election_year: 2020, imported_at: Time.utc(2026, 12, 10))

      expect(file.stale?(nil, deputies_added_at: Time.utc(2026, 12, 11))).to be(true)
    end
  end
end
