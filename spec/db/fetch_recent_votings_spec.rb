require "rails_helper"
require Rails.root.join(Dir["db/data/*_fetch_recent_votings.rb"].first)

RSpec.describe FetchRecentVotings do
  include ActiveJob::TestHelper

  it "queues the recent votings once there are deputies" do
    create(:deputy)

    expect { described_class.new.up }.to have_enqueued_job(FetchRecentVotingsJob)
  end

  it "does nothing on a fresh database" do
    expect { described_class.new.up }.not_to have_enqueued_job(FetchRecentVotingsJob)
  end
end
