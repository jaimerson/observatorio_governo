require "rails_helper"
require "rake"

RSpec.describe "database backup flows" do
  let(:storage) { instance_double(DatabaseBackup::Storage) }
  let(:calls) { [] }

  before do
    stub_const("ENV", ENV.to_hash.merge("S3_DATABASE_BACKUPS_BUCKET" => "prod-bucket",
                                       "S3_DEV_DATABASE_BACKUPS_BUCKET" => "dev-bucket"))
    allow($stdout).to receive(:puts)
  end

  def database(name, **options)
    instance_double(DatabaseBackup::Postgres, **options).tap do |double|
      %i[dump verify restore run_file execute wait_until_ready].each do |method|
        allow(double).to receive(method) do |*args, **kwargs|
          calls << [ name, method, *args.map { |arg| arg.is_a?(Pathname) || arg.to_s.start_with?("/") ? File.basename(arg.to_s) : arg } ]
          File.write(args.first, "PGDMP") if method == :dump
        end
      end
    end
  end

  describe DatabaseBackup::Production do
    it "dumps, checks the dump, then uploads it to the production bucket as latest.dump" do
      production = database(:production)
      allow(storage).to receive(:upload) { |path, **options| calls << [ :upload, File.basename(path), options ] }

      described_class.new(database: production, storage: storage).run

      expect(calls).to eq([ [ :production, :dump, "latest.dump" ], [ :production, :verify, "latest.dump" ],
                            [ :upload, "latest.dump", { bucket: "prod-bucket" } ] ])
    end

    it "uploads nothing when the dump fails, leaving the previous latest.dump" do
      production = database(:production)
      allow(production).to receive(:dump).and_raise(DatabaseBackup::Error, "pg_dump failed")

      expect(storage).not_to receive(:upload)
      expect { described_class.new(database: production, storage: storage).run }.to raise_error(DatabaseBackup::Error)
    end

    it "uploads nothing when the dump does not read back" do
      production = database(:production)
      allow(production).to receive(:verify).and_raise(DatabaseBackup::Error, "pg_restore failed")

      expect(storage).not_to receive(:upload)
      expect { described_class.new(database: production, storage: storage).run }.to raise_error(DatabaseBackup::Error)
    end

    it "needs its bucket" do
      stub_const("ENV", ENV.to_hash.except("S3_DATABASE_BACKUPS_BUCKET"))

      expect { described_class.new(database: database(:production), storage: storage).run }
        .to raise_error(DatabaseBackup::Error, /S3_DATABASE_BACKUPS_BUCKET is not set/)
    end
  end

  describe DatabaseBackup::Development do
    let(:scratch) { database(:scratch, local?: true) }

    before do
      allow(storage).to receive(:download) do |path, **options|
        calls << [ :download, File.basename(path), options ]
        File.write(path, "PGDMP")
      end
      allow(storage).to receive(:upload) { |path, **options| calls << [ :upload, File.basename(path), options ] }
    end

    it "restores the production dump, scrubs it, and uploads the new dump to the development bucket" do
      described_class.new(scratch: scratch, storage: storage).run

      expect(calls).to eq([
        [ :download, "production.dump", { bucket: "prod-bucket" } ],
        [ :scratch, :wait_until_ready ],
        [ :scratch, :restore, "production.dump" ],
        [ :scratch, :run_file, "obfuscate.sql" ],
        [ :scratch, :execute, "UPDATE ar_internal_metadata SET value = 'development' WHERE key = 'environment'" ],
        [ :scratch, :dump, "latest.dump" ],
        [ :scratch, :verify, "latest.dump" ],
        [ :upload, "latest.dump", { bucket: "dev-bucket" } ]
      ])
    end

    it "publishes nothing when the scrubbing script fails" do
      allow(scratch).to receive(:run_file).and_raise(DatabaseBackup::Error, "psql failed")

      expect(storage).not_to receive(:upload)
      expect { described_class.new(scratch: scratch, storage: storage).run }.to raise_error(DatabaseBackup::Error)
    end

    it "refuses a scratch database that is not local, before downloading anything" do
      remote = database(:remote, local?: false)

      expect(storage).not_to receive(:download)
      expect { described_class.new(scratch: remote, storage: storage).run }
        .to raise_error(DatabaseBackup::Error, /local database/)
    end

    it "refuses to publish over the production bucket" do
      stub_const("ENV", ENV.to_hash.merge("S3_DEV_DATABASE_BACKUPS_BUCKET" => "prod-bucket"))

      expect(storage).not_to receive(:download)
      expect { described_class.new(scratch: scratch, storage: storage).run }
        .to raise_error(DatabaseBackup::Error, /must not be the production one/)
    end

    it "ships script/obfuscate.sql, which drops the candidates who are not deputies" do
      sql = File.read(described_class::OBFUSCATE_SQL)

      expect(sql).to include("DELETE FROM candidacies WHERE deputy_id IS NULL;")
      expect(sql).to include("DELETE FROM declared_assets WHERE candidacy_id IN")
      expect(sql).to include("UPDATE news_articles SET description = NULL;")
    end

    it "drops every account, leaving the three sample users" do
      User.create!(name: "Pessoa Real", email: "real@pessoa.test", google_uid: "g-9", token: "secret")
      # \ir is psql's include: inline it to run the real script here.
      script = File.read(described_class::OBFUSCATE_SQL).sub("\\ir sample_users.sql") do
        File.read(Rails.root.join("script/sample_users.sql"))
      end

      Follow.add(User.first, create(:deputy))
      ActiveRecord::Base.connection.execute(script)
      expect(Follow.count).to eq(0)

      expect(User.order(:email).pluck(:email)).to eq(%w[ana@example.com bruno@example.com carla@example.com])
      expect(User.samples.count).to eq(3)
      expect(User.pluck(:google_uid, :token).flatten.compact).to be_empty
    end
  end

  describe DatabaseBackup::Fetch do
    let(:dir) { Dir.mktmpdir }
    let(:path) { File.join(dir, "nested", "development.dump") }

    after { FileUtils.rm_rf(dir) }

    it "downloads when there is no local file yet" do
      expect(storage).to receive(:download).with(path, bucket: "dev-bucket", newer_than: nil).and_return(:downloaded)

      expect(described_class.new(path: path, storage: storage).run).to eq(:downloaded)
    end

    it "only asks for a version newer than the local file" do
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, "old")
      stamp = Time.utc(2026, 12, 1)
      File.utime(stamp, stamp, path)
      expect(storage).to receive(:download).with(path, bucket: "dev-bucket", newer_than: stamp).and_return(:not_modified)

      expect(described_class.new(path: path, storage: storage).run).to eq(:not_modified)
    end
  end

  %w[production development].each do |name|
    describe "rake backup:#{name}" do
      before do
        Rails.application.load_tasks unless Rake::Task.task_defined?("backup:#{name}")
        Rake::Task["backup:#{name}"].reenable
      end

      it "reports a failure to Sentry and fails the Job" do
        allow("DatabaseBackup::#{name.capitalize}".constantize).to receive(:new)
          .and_raise(DatabaseBackup::Error, "boom")
        expect(IssueReporter).to receive(:error)
          .with(/backup \(#{name}\) failed: DatabaseBackup::Error: boom/, fingerprint: "database-backup-#{name}")

        expect { Rake::Task["backup:#{name}"].invoke }.to raise_error(SystemExit) { |e| expect(e.status).to eq(1) }
      end
    end
  end
end
