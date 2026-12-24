require "rails_helper"

RSpec.describe Candidacy do
  describe ".link_deputies" do
    it "ties candidacies to the deputy with the same CPF, and only those" do
      deputy = create(:deputy, cpf: "11111111111")
      mine = create(:candidacy, cpf: "11111111111")
      other = create(:candidacy, cpf: "22222222222")
      unknown = create(:candidacy, cpf: nil)

      expect(described_class.link_deputies).to eq(1)

      expect(mine.reload.deputy).to eq(deputy)
      expect([ other, unknown ].map { |c| c.reload.deputy_id }).to eq([ nil, nil ])
    end

    it "links a deputy whose CPF arrived after the candidacy" do
      candidacy = create(:candidacy, cpf: "11111111111")
      expect(described_class.link_deputies).to eq(0)

      deputy = create(:deputy, cpf: "11111111111")
      LinkCandidaciesJob.perform_now

      expect(candidacy.reload.deputy).to eq(deputy)
    end
  end

  describe ".refresh_asset_totals" do
    it "sums each candidacy's lines, for one election only" do
      a = create(:candidacy, election_year: 2022)
      create(:declared_asset, candidacy: a, value_cents: 100)
      create(:declared_asset, candidacy: a, value_cents: 250)
      empty = create(:candidacy, election_year: 2022)
      elsewhere = create(:candidacy, election_year: 2018)

      described_class.refresh_asset_totals(2022)

      expect(a.reload).to have_attributes(assets_total_cents: 350, assets_count: 2)
      expect(empty.reload).to have_attributes(assets_total_cents: 0, assets_count: 0)
      expect(elsewhere.reload.assets_total_cents).to be_nil
    end
  end

  it "moves updated_at only for the candidacies whose figures changed (the sitemap reads it)" do
    unchanged = create(:candidacy, election_year: 2022, assets_total_cents: 100, assets_count: 1, updated_at: 1.year.ago)
    create(:declared_asset, candidacy: unchanged, value_cents: 100)
    changed = create(:candidacy, election_year: 2022, assets_total_cents: 100, assets_count: 1, updated_at: 1.year.ago)
    create(:declared_asset, candidacy: changed, value_cents: 300)

    described_class.refresh_asset_totals(2022)

    expect(unchanged.reload.updated_at).to be < 1.day.ago
    expect(changed.reload.updated_at).to be > 1.minute.ago
  end

  it "never shows the CPF when inspected" do
    expect(build(:candidacy, cpf: "12345678901").inspect).not_to include("12345678901")
  end
end
