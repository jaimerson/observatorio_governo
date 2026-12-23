# Database backups, run by Kubernetes CronJobs (k8s/app/30-backups.yml) and by `bin/load_dump`:
#
#   DatabaseBackup::Production   pg_dump production            -> S3_DATABASE_BACKUPS_BUCKET/latest.dump
#   DatabaseBackup::Development  that dump, restored into a throwaway database, scrubbed by
#                                script/obfuscate.sql, dumped   -> S3_DEV_DATABASE_BACKUPS_BUCKET/latest.dump
#   DatabaseBackup::Fetch        downloads the development dump for a developer (bin/load_dump)
#
# AWS credentials and region come from the environment (AWS_ACCESS_KEY_ID, AWS_SECRET_ACCESS_KEY, AWS_REGION).
# Developers: Fetch downloads the development dump, Load replaces the development database with it.
module DatabaseBackup
  KEY = "latest.dump".freeze

  class Error < StandardError; end

  # Where bin/download_dump puts the development dump, and bin/load_dump reads it.
  def self.development_dump_path
    Rails.root.join("tmp/development.dump").to_s
  end

  def self.bucket(variable)
    ENV[variable].presence || raise(Error, "#{variable} is not set")
  end

  # Scratch space for dumps: an emptyDir in the CronJobs, tmp/backups elsewhere.
  def self.work_dir(&block)
    base = ENV["BACKUP_DIR"].presence || Rails.root.join("tmp/backups").to_s
    FileUtils.mkdir_p(base)
    Dir.mktmpdir("backup", base, &block)
  end
end
