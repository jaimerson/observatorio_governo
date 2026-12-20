require "rails_helper"

RSpec.describe DeputyDecorator do
  let(:view) { ApplicationController.new.view_context }

  def decorate(deputy) = described_class.new(deputy, view)

  it "delegates everything else to the deputy" do
    deputy = create(:deputy, name: "Maria Silva")

    expect(decorate(deputy)).to have_attributes(name: "Maria Silva", external_id: deputy.external_id)
    expect(decorate(deputy).to_param).to eq(deputy.to_param)
  end

  describe "#birth" do
    it "joins the date and the place" do
      state = create(:state, abbreviation: "PE")
      deputy = build(:deputy, birth_date: Date.new(1980, 5, 17), birth_city: "Recife", birth_state: state)

      expect(decorate(deputy).birth).to include("17 de maio de 1980", "Recife/PE")
    end

    it "shows just the date when the place is unknown, and nothing without a date" do
      expect(decorate(build(:deputy, birth_date: Date.new(1980, 5, 17), birth_city: nil)).birth).to eq("17 de maio de 1980")
      expect(decorate(build(:deputy, birth_date: nil, birth_city: "Recife")).birth).to be_nil
    end

    it "shows the city alone when the state is unknown" do
      expect(decorate(build(:deputy, birth_date: Date.new(1980, 5, 17), birth_city: "Recife")).birth).to include("Recife")
    end
  end

  it "labels sex, party and the deceased date, or returns nil" do
    party = build(:party, identifier: "PT", name: "Partido dos Trabalhadores")
    full = decorate(build(:deputy, sex: "F", party: party, died_on: Date.new(2020, 1, 2)))

    expect(full.sex_label).to eq("Feminino")
    expect(full.party_label).to eq("PT · Partido dos Trabalhadores")
    expect(full.deceased).to include("2 de janeiro de 2020")

    bare = decorate(build(:deputy, sex: nil, party: nil, died_on: nil))
    expect([ bare.sex_label, bare.party_label, bare.deceased ]).to all(be_nil)
  end

  describe "contact" do
    it "prefers the office email and builds mailto and tel links" do
      deputy = decorate(build(:deputy, email: "own@camara.leg.br", office_email: "gab@camara.leg.br", office_phone: "3215-5639"))

      expect(deputy.contact_email).to eq("gab@camara.leg.br")
      expect(deputy.email_link).to include('href="mailto:gab@camara.leg.br"')
      expect(deputy.phone_link).to include('href="tel:+556132155639"')
      expect(deputy).to be_contact
    end

    it "describes the office only when the room is known" do
      expect(decorate(build(:deputy, office_room: nil, office_building: "4")).office).to be_nil
      expect(decorate(build(:deputy, office_room: "639", office_building: "4", office_floor: "6")).office).to include("639")
    end

    it "has no contact at all when nothing is known" do
      deputy = decorate(build(:deputy, email: nil, office_email: nil, office_room: nil, office_phone: nil, website_url: nil, social_urls: []))

      expect(deputy).not_to be_contact
      expect([ deputy.email_link, deputy.phone_link, deputy.website_link, deputy.social_links ]).to all(be_blank)
    end

    it "links social profiles without the scheme, and drops unsafe URLs" do
      links = decorate(build(:deputy, social_urls: [ "https://www.instagram.com/maria", "javascript:alert(1)" ])).social_links

      expect(links).to include(">instagram.com/maria<", 'rel="noopener nofollow"')
      expect(links).not_to include("javascript:")
    end
  end

  describe "#external_api_url" do
    it "is built from a fixed host and the numeric id, never from stored data" do
      deputy = decorate(build(:deputy, external_id: 204_450, uri: "javascript:alert(1)"))

      expect(deputy.external_api_url).to eq("https://dadosabertos.camara.leg.br/api/v2/deputados/204450")
      expect(described_class::SOURCE_LABEL).to eq("dadosabertos.camara.leg.br")
    end
  end

  it "knows whether details were fetched" do
    expect(decorate(build(:deputy, details_fetched_at: nil))).not_to be_details_fetched
    expect(decorate(build(:deputy, details_fetched_at: Time.current))).to be_details_fetched
  end
end
