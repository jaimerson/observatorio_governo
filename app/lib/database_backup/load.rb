module DatabaseBackup
  # `bin/load_dump`: replaces the development database with a dump (DatabaseBackup.development_dump_path).
  # The old database is dropped (other connections are cut off) and recreated, so everything in it is lost.
  class Load
    def initialize(path: DatabaseBackup.development_dump_path)
      @path = path
    end

    def run
      raise Error, "refusing to replace a database outside the development environment" unless Rails.env.development?
      raise Error, "#{@path} does not exist: run bin/download_dump first" unless File.exist?(@path)

      config = ActiveRecord::Base.connection_db_config.configuration_hash
      name = config.fetch(:database)
      quoted = %("#{name.gsub('"', '""')}")
      admin = Postgres.from_config(config, database: "postgres")
      target = Postgres.from_config(config, database: name)

      target.verify(@path) # a truncated file must not cost us the current database
      admin.execute("DROP DATABASE IF EXISTS #{quoted} WITH (FORCE)")
      admin.execute("CREATE DATABASE #{quoted}")
      target.restore(@path)
      name
    end
  end
end
