# Run by the backup CronJobs (k8s/app/30-backups.yml). A failure is reported to Sentry and fails the Job.
namespace :backup do
  {
    production: [ "Production", "Dump the production database to the production backups bucket" ],
    development: [ "Development", "Scrub the latest production dump into the development bucket" ]
  }.each do |name, (runner, description)|
    desc description
    task name => :environment do
      "DatabaseBackup::#{runner}".constantize.new.run
    rescue StandardError => e
      IssueReporter.error("Database backup (#{name}) failed: #{e.class}: #{e.message}",
                          fingerprint: "database-backup-#{name}")
      exit 1
    end
  end
end
