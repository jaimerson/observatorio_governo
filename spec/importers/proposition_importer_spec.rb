require "rails_helper"

RSpec.describe PropositionImporter do
  let(:deputy) { create(:deputy) }
  let(:item) { { "id" => 10, "siglaTipo" => "PL", "numero" => 5, "ano" => 2025, "ementa" => "Dispõe sobre algo", "dataApresentacao" => "2025-03-10T09:00" } }

  describe ".listing" do
    it "stores the bill and links the deputy as an author, idempotently" do
      2.times { described_class.listing(deputy, "dados" => [ item ]) }

      expect(Proposition.pluck(:external_id, :type_code, :presented_on, :summary)).to eq([ [ 10, "PL", Date.new(2025, 3, 10), "Dispõe sobre algo" ] ])
      expect(deputy.propositions.count).to eq(1)
    end

    it "keeps a status already fetched" do
      create(:proposition, external_id: 10, status_code: 1140, status_fetched_at: 1.day.ago)

      described_class.listing(deputy, "dados" => [ item ])

      expect(Proposition.find_by!(external_id: 10).status_code).to eq(1140)
    end

    it "shares a bill between co-authors" do
      other = create(:deputy)
      [ deputy, other ].each { |d| described_class.listing(d, "dados" => [ item ]) }

      expect([ Proposition.count, PropositionAuthorship.count ]).to eq([ 1, 2 ])
    end

    it "copes with a missing date" do
      described_class.listing(deputy, "dados" => [ item.merge("dataApresentacao" => nil) ])
      expect(Proposition.first.presented_on).to be_nil
    end
  end

  describe ".status" do
    it "stores where the bill stands" do
      bill = create(:proposition)

      described_class.status(bill, "dados" => { "statusProposicao" => { "codSituacao" => 1140, "descricaoSituacao" => "Transformado em Norma Jurídica" } })

      expect(bill.reload).to have_attributes(status_code: 1140, status_description: "Transformado em Norma Jurídica")
      expect(bill.status_fetched_at).to be_present
    end

    it "keeps the link to the full text on the Câmara site, only if it is http(s)" do
      bill = create(:proposition)
      described_class.status(bill, "dados" => { "urlInteiroTeor" => "https://www.camara.leg.br/x?codteor=1", "statusProposicao" => {} })
      expect(bill.reload.full_text_url).to eq("https://www.camara.leg.br/x?codteor=1")

      described_class.status(bill, "dados" => { "urlInteiroTeor" => "javascript:alert(1)", "statusProposicao" => {} })
      expect(bill.reload.full_text_url).to be_nil
    end
  end
end
