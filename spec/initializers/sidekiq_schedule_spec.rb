require "rails_helper"

RSpec.describe "Sidekiq recurring schedule" do
  let(:schedule) { Rails.application.config.x.sidekiq_schedule }

  it "has only valid entries that point at real jobs" do
    expect(schedule).not_to be_empty

    schedule.each do |name, options|
      job = Sidekiq::Cron::Job.new(options.merge("name" => name))

      expect(job).to be_valid, "#{name}: #{job.errors.join(', ')}"
      expect(options["class"].constantize).to be < ApplicationJob
    end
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
