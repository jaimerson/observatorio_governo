require "rails_helper"

RSpec.describe DeviceName do
  {
    "Mozilla/5.0 (X11; Linux x86_64; rv:130.0) Gecko/20100101 Firefox/130.0" => "Firefox · Linux",
    "Mozilla/5.0 (Windows NT 10.0) AppleWebKit/537.36 Chrome/130.0 Safari/537.36 Edg/130.0" => "Edge · Windows",
    "Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Chrome/130.0 Mobile Safari/537.36" => "Chrome · Android",
    "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605 Version/17 Safari/604" => "Safari · iPhone",
    "curl/8.0" => nil, nil => nil
  }.each do |agent, name|
    it("names #{name.inspect}") { expect(described_class.from(agent)).to eq(name) }
  end
end
