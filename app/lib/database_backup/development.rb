module DatabaseBackup
  # Builds the development dump: the latest production dump is restored into a throwaway PostgreSQL (a sidecar of
  # the Job, SCRATCH_DATABASE_URL), scrubbed with script/obfuscate.sql, dumped again and uploaded to
  # S3_DEV_DATABASE_BACKUPS_BUCKET/latest.dump. It never connects to the real database, and it refuses to run
  # unless the scratch database is on this machine.
  class Development
    OBFUSCATE_SQL = Rails.root.join("script/obfuscate.sql")

    def initialize(scratch: Postgres.new(ENV.fetch("SCRATCH_DATABASE_URL")), storage: Storage.new)
      @scratch = scratch
      @storage = storage
    end

    def run
      source = DatabaseBackup.bucket("S3_DATABASE_BACKUPS_BUCKET")
      target = DatabaseBackup.bucket("S3_DEV_DATABASE_BACKUPS_BUCKET")
      raise Error, "the development bucket must not be the production one" if source == target
      raise Error, "SCRATCH_DATABASE_URL must point at a local database" unless @scratch.local?

      DatabaseBackup.work_dir do |dir|
        production_dump = File.join(dir, "production.dump")
        development_dump = File.join(dir, KEY)

        @storage.download(production_dump, bucket: source)
        @scratch.wait_until_ready
        @scratch.restore(production_dump)
        File.delete(production_dump) # one copy of the unscrubbed data on disk at a time
        @scratch.run_file(OBFUSCATE_SQL)
        # The dump comes from production, but it is for development databases: Rails refuses destructive tasks
        # (db:drop, db:reset...) on a database whose recorded environment differs from the current one.
        @scratch.execute("UPDATE ar_internal_metadata SET value = 'development' WHERE key = 'environment'")
        @scratch.dump(development_dump)
        @scratch.verify(development_dump)
        @storage.upload(development_dump, bucket: target)
        puts "Uploaded the obfuscated dump (#{File.size(development_dump)} bytes) to s3://#{target}/#{KEY}"
      end
    end
  end
end
