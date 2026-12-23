module DatabaseBackup
  # Dumps the production database to S3_DATABASE_BACKUPS_BUCKET/latest.dump. A dump that fails or does not read
  # back never replaces the previous latest.dump.
  class Production
    def initialize(database: Postgres.new(ENV.fetch("DATABASE_URL")), storage: Storage.new)
      @database = database
      @storage = storage
    end

    def run
      bucket = DatabaseBackup.bucket("S3_DATABASE_BACKUPS_BUCKET")
      DatabaseBackup.work_dir do |dir|
        file = File.join(dir, KEY)
        @database.dump(file)
        @database.verify(file)
        @storage.upload(file, bucket: bucket)
        puts "Uploaded the production dump (#{File.size(file)} bytes) to s3://#{bucket}/#{KEY}"
      end
    end
  end
end
