namespace :fetch do
  desc "Fetch all parties from the Câmara API into the parties table (runs in Sidekiq)"
  task parties: :environment do
    FetchPartiesJob.perform_later
    puts "Enqueued FetchPartiesJob. Make sure a worker is running (bin/dev, or bundle exec sidekiq -C config/sidekiq.yml)."
  end
end
