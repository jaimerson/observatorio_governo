module DatabaseBackup
  # `bin/download_dump`: downloads the development dump to `path`, unless S3 has nothing newer than the file there.
  class Fetch
    def initialize(path: DatabaseBackup.development_dump_path, storage: Storage.new)
      @path = path
      @storage = storage
    end

    # Returns :downloaded or :not_modified.
    def run
      bucket = DatabaseBackup.bucket("S3_DEV_DATABASE_BACKUPS_BUCKET")
      FileUtils.mkdir_p(File.dirname(@path))
      # The file's modification time is the object's Last-Modified (set by Storage#download), so "newer" is exact.
      newer_than = File.mtime(@path) if File.exist?(@path)
      @storage.download(@path, bucket: bucket, newer_than: newer_than)
    end
  end
end
