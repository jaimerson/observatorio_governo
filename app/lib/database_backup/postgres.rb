module DatabaseBackup
  # The PostgreSQL command-line tools against one database. Credentials go to them as PG* environment variables,
  # never in a command line (which any process in the container can read).
  class Postgres
    LOCAL_HOSTS = %w[localhost 127.0.0.1 ::1 [::1]].freeze

    # From a Rails database configuration (which may name a socket directory as its host, so no URL).
    def self.from_config(config, database: config[:database])
      new(env: { "PGHOST" => config[:host], "PGPORT" => config[:port]&.to_s, "PGDATABASE" => database,
                 "PGUSER" => config[:username], "PGPASSWORD" => config[:password] })
    end

    def initialize(url = nil, env: nil)
      if env
        @env = env.reject { |_, value| value.blank? }
        @host = @env["PGHOST"]
        @database = @env["PGDATABASE"]
        return
      end

      uri = URI.parse(url)
      @host = uri.host
      @database = CGI.unescape(uri.path.to_s.delete_prefix("/"))
      query = URI.decode_www_form(uri.query.to_s).to_h
      @env = {
        "PGHOST" => uri.host, "PGPORT" => uri.port&.to_s, "PGDATABASE" => @database,
        "PGUSER" => uri.user && CGI.unescape(uri.user), "PGPASSWORD" => uri.password && CGI.unescape(uri.password),
        "PGSSLMODE" => query["sslmode"]
      }.reject { |_, value| value.blank? }
    end

    # True for a server in the same pod/machine: the guard that keeps the scrubbing job off the real database.
    def local?
      LOCAL_HOSTS.include?(@host)
    end

    def ready?
      system(@env, "pg_isready", "--quiet")
    end

    def wait_until_ready(timeout: 120)
      deadline = now + timeout
      until ready?
        raise Error, "the database did not become ready in #{timeout}s" if now > deadline

        sleep 2
      end
    end

    # Custom format: compressed, and pg_restore can pick from it.
    def dump(path)
      run!("pg_dump", "--format=custom", "--no-owner", "--no-acl", "--file=#{path}")
    end

    # Reads the whole archive's table of contents, which fails on a truncated or corrupt file.
    def verify(path)
      run!("pg_restore", "--list", path.to_s, out: File::NULL)
    end

    def restore(path)
      run!("pg_restore", "--exit-on-error", "--no-owner", "--no-acl", "--dbname=#{@database}", path.to_s)
    end

    # All or nothing: the first error aborts and rolls back everything.
    def run_file(path)
      run!("psql", "--no-psqlrc", "--set=ON_ERROR_STOP=1", "--single-transaction", "--quiet", "--file=#{path}",
           out: File::NULL)
    end

    def execute(sql)
      run!("psql", "--no-psqlrc", "--set=ON_ERROR_STOP=1", "--quiet", "--command=#{sql}", out: File::NULL)
    end

    private

    def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    def run!(*command, **options)
      system(@env, *command, **options) || raise(Error, "#{command.first} failed (#{$?})")
    end
  end
end
