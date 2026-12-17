require "rails_helper"

RSpec.describe DeputiesHelper, type: :helper do
  describe "#phone_link" do
    it "formats a local number with the Brasília area code and links it as tel:" do
      html = helper.phone_link("3215-5639")

      expect(html).to include(">(61) 3215-5639</a>", 'href="tel:+556132155639"')
    end

    it "accepts the number without the dash" do
      expect(helper.phone_link("32155639")).to include('href="tel:+556132155639"')
    end

    it "leaves anything else as unlinked text" do
      expect(helper.phone_link("ramal 123")).to eq("ramal 123")
      expect(helper.phone_link("javascript:alert(1)")).not_to include("<a")
    end

    it "returns nil for a blank number" do
      expect(helper.phone_link(nil)).to be_nil
      expect(helper.phone_link("")).to be_nil
    end
  end
end
