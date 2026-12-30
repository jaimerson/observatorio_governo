require "rails_helper"

RSpec.describe "news jobs" do
  include ActiveJob::TestHelper
  include ActiveSupport::Testing::TimeHelpers

  let(:source) { news_source }
  let(:client) { instance_double(News::Client) }
  let(:response) { News::Client::Response.new(body: news_fixture("rss.xml"), etag: '"v1"', last_modified: nil) }

  before do
    travel_to Time.zone.parse("2026-12-26 15:00")
    allow(NewsSource).to receive_messages(all: [ source ])
    allow(News::Client).to receive(:new).and_return(client)
  end

  describe FetchNewsFeedJob do
    it "stores the articles and then the validators, which it sends the next time" do
      allow(client).to receive(:get).and_return(response)
      described_class.perform_now(source.key)

      expect(NewsArticle.count).to eq(2)
      expect(NewsFeed.sole).to have_attributes(etag: '"v1"', fetched_at: Time.current)

      allow(client).to receive(:get).and_return(News::Client::Response.new(body: nil, etag: '"v1"', last_modified: nil))
      described_class.perform_now(source.key)
      expect(client).to have_received(:get).with(source.url, etag: '"v1"', last_modified: nil)
    end

    it "does nothing for a source that is disabled or gone" do
      allow(NewsSource).to receive(:all).and_return([ news_source(enabled: false) ])

      described_class.perform_now(source.key)
      described_class.perform_now("gone")

      expect(News::Client).not_to have_received(:new)
    end

    it "retries a failure, then reports it with a fingerprint for the source" do
      allow(client).to receive(:get).and_raise(News::Error, "HTTP 503")
      allow(IssueReporter).to receive(:warn)

      perform_enqueued_jobs { described_class.perform_later(source.key) }

      expect(client).to have_received(:get).exactly(3).times
      expect(IssueReporter).to have_received(:warn)
        .with("News feed exemplo failed: HTTP 503", fingerprint: [ "news-feed-failed", "exemplo" ])
    end

    it "comes back when throttled briefly, and leaves a long wait to the next scheduled run" do
      allow(client).to receive(:get).and_raise(News::Throttled.new(2))
      expect { described_class.perform_now(source.key) }.to have_enqueued_job(described_class)

      allow(client).to receive(:get).and_raise(News::Throttled.new(3_600))
      expect { described_class.perform_now(source.key) }.not_to have_enqueued_job
    end
  end

  describe ScheduleNewsFetchJob do
    it "queues only the sources that are due" do
      allow(NewsSource).to receive(:all).and_return([ source, news_source(key: "off", enabled: false) ])

      expect { described_class.perform_now }.to have_enqueued_job(FetchNewsFeedJob).with("exemplo").exactly(:once)
      expect { described_class.perform_now }.not_to have_enqueued_job

      travel 30.minutes
      expect { described_class.perform_now }.to have_enqueued_job(FetchNewsFeedJob)
    end

    it "takes the same few queries however many sources there are" do
      allow(NewsSource).to receive(:all).and_return(%w[a b c].map { |key| news_source(key: key) })
      queries = []
      record = ->(*, payload) { queries << payload[:sql][/\A\w+/] unless %w[SCHEMA TRANSACTION].include?(payload[:name]) }
      run = -> { ActiveSupport::Notifications.subscribed(record, "sql.active_record") { described_class.perform_now } }

      run.call # the first time also creates the rows
      expect(queries).to eq(%w[SELECT INSERT SELECT UPDATE])

      queries.clear
      travel 30.minutes
      run.call
      expect(queries).to eq(%w[SELECT UPDATE])
      expect(NewsFeed.where(requested_at: Time.current).count).to eq(3)
    end
  end
end
