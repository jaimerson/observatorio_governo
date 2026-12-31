require "rails_helper"

RSpec.describe "Sidekiq recurring schedule" do
  include ActiveJob::TestHelper

  let(:schedule) { Rails.application.config.x.sidekiq_schedule }

  it "has only valid entries that point at real jobs" do
    expect(schedule).not_to be_empty

    schedule.each do |name, options|
      job = Sidekiq::Cron::Job.new(options.merge("name" => name))

      expect(job).to be_valid, "#{name}: #{job.errors.join(', ')}"
      expect(options["class"].constantize).to be < ApplicationJob
    end
  end

  # What the schedule really enqueues must be something the job's perform accepts.
  it "can perform every entry that passes arguments, as sidekiq-cron enqueues it" do
    with_args = schedule.select { |_, options| options.key?("args") }
    expect(with_args).not_to be_empty

    with_args.each do |name, options|
      clear_enqueued_jobs
      Sidekiq::Cron::Job.new(options.merge("name" => "spec_#{name}")).enqueue!

      expect(enqueued_jobs.size).to eq(1), name
      expect { perform_enqueued_jobs }.not_to raise_error, name
    end
  end

  it "rebuilds the whole feed at night" do
    allow(FeedBuilder).to receive(:call)

    Sidekiq::Cron::Job.new(schedule.fetch("rebuild_feed").merge("name" => "spec_rebuild_feed")).enqueue!
    perform_enqueued_jobs

    expect(FeedBuilder).to have_received(:call).with(since: nil)
  end

  it "starts the daily chain at 03:00 São Paulo time" do
    entry = schedule.fetch("fetch_camara_data")

    expect(entry).to include("class" => "FetchStatesJob", "cron" => "0 3 * * * America/Sao_Paulo", "active_job" => true)
  end

  it "can be loaded the way the server loads it" do
    allow(Sidekiq::Cron::Job).to receive(:load_from_hash!)

    Sidekiq::Cron::Job.load_from_hash!(schedule, source: "schedule")

    expect(Sidekiq::Cron::Job).to have_received(:load_from_hash!).with(schedule, source: "schedule")
  end
end
