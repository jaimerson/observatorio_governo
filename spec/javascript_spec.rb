require "rails_helper"
require "open3"

# The photo cloud's physics is plain JavaScript with no DOM (app/javascript/lib), so
# it is unit-tested with Node's built-in runner and no npm packages.
RSpec.describe "JavaScript unit tests" do
  it "pass (node --test spec/javascript)" do
    unless system("node", "--version", out: File::NULL, err: File::NULL)
      raise "node is required to run the JavaScript tests" if ENV["CI"]

      skip "node is not installed"
    end

    output, status = Open3.capture2e("node", "--test", Rails.root.join("spec/javascript").to_s)

    expect(status).to be_success, output
  end
end
