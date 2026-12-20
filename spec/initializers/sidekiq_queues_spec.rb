require "rails_helper"

# A job on a queue no worker listens to never runs, and nothing complains.
RSpec.describe "Sidekiq queues" do
  # sidekiq.yml uses Sidekiq's `:queues:` symbol-key style, so symbols must be permitted.
  let(:config) { YAML.safe_load(ERB.new(Rails.root.join("config/sidekiq.yml").read).result, permitted_classes: [ Symbol ]) }
  let(:processed) { config.fetch(:queues).map(&:to_s) }

  it "processes the queue Searchkick uses for async indexing" do
    expect(processed).to include(Searchkick.queue_name.to_s)
  end

  it "processes the queue of every job in the app" do
    Rails.application.eager_load!
    # Sentry's own job (sentry-rails) subclasses ApplicationJob but is never used: events are sent inline.
    queues = ApplicationJob.descendants.reject { |job| job.name.start_with?("Sentry::") }.map(&:queue_name).uniq

    expect(processed).to include(*queues)
  end
end
