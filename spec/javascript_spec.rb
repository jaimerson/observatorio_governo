require "rails_helper"
require "open3"

# The photo cloud's physics is plain JavaScript with no DOM (app/javascript/lib), so
# it is unit-tested with Node's built-in runner and no npm packages.
RSpec.describe "JavaScript unit tests" do
  it "pass (node --test spec/javascript/*.test.mjs)" do
    unless system("node", "--version", out: File::NULL, err: File::NULL)
      raise "node is required to run the JavaScript tests" if ENV["CI"]

      skip "node is not installed"
    end

    # Explicit files: newer Node versions treat a directory argument as a module to run.
    files = Rails.root.glob("spec/javascript/*.test.mjs").map(&:to_s).sort
    expect(files).not_to be_empty

    output, status = Open3.capture2e("node", "--test", *files)

    expect(status).to be_success, output
  end
end
