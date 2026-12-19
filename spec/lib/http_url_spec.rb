require "rails_helper"

RSpec.describe HttpUrl do
  it "keeps only plain http(s) URLs" do
    expect(described_class.sanitize("https://example.com/a")).to eq("https://example.com/a")
    expect(described_class.sanitize(" http://example.com ")).to eq("http://example.com")
    [ "javascript:alert(1)", "data:text/html,x", "ftp://example.com", "//example.com", "not a url", "", nil, "https://" ].each do |bad|
      expect(described_class.sanitize(bad)).to be_nil, "expected #{bad.inspect} to be rejected"
    end
  end
end
