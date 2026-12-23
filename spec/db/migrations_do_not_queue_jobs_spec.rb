require "rails_helper"

# Schema migrations run before the new code is rolled out, so a job queued from one can reach a
# Sidekiq pod that doesn't know it yet. Anything that queues jobs belongs in db/data.
RSpec.describe "db/migrate" do
  it "does not queue jobs" do
    offenders = Dir[Rails.root.join("db/migrate/*.rb")].select do |path|
      File.read(path).match?(/perform_later|perform_async|\.set\(wait|\.reindex/)
    end

    expect(offenders.map { |p| File.basename(p) }).to be_empty
  end
end
