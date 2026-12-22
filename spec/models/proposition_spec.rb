require "rails_helper"

RSpec.describe Proposition do
  describe ".status_stale" do
    it "wants bills never checked, and only the kinds we count as projects" do
      bill = create(:proposition)
      create(:proposition, type_code: "REQ")

      expect(described_class.status_stale).to eq([ bill ])
    end

    it "rechecks recent bills monthly, but never laws or old bills" do
      stale = create(:proposition, presented_on: 1.year.ago, status_code: 915, status_fetched_at: 40.days.ago)
      create(:proposition, presented_on: 1.year.ago, status_code: 915, status_fetched_at: 5.days.ago)
      create(:proposition, presented_on: 1.year.ago, status_code: described_class::BECAME_LAW, status_fetched_at: 40.days.ago)
      create(:proposition, presented_on: 10.years.ago, status_code: 915, status_fetched_at: 40.days.ago)
      nil_status = create(:proposition, presented_on: 2.years.ago, status_code: nil, status_fetched_at: 40.days.ago)

      expect(described_class.status_stale).to contain_exactly(stale, nil_status)
    end
  end

  it "links to the bill's page on the Câmara's site, built from our own id" do
    bill = build(:proposition, external_id: 2_345_678)

    expect(bill.camara_url).to eq("https://www.camara.leg.br/proposicoesWeb/fichadetramitacao?idProposicao=2345678")
  end

  it "counts bills that became law or await the Senate as approved" do
    law = create(:proposition, type_code: "PL", status_code: described_class::BECAME_LAW)
    senate = create(:proposition, type_code: "PL", status_code: described_class::AWAITING_SENATE)
    create(:proposition, type_code: "PL", status_code: 915)

    expect(described_class.approved).to contain_exactly(law, senate)
  end
end
