require "rails_helper"

RSpec.describe DatabaseBackup::Load do
  let(:dir) { Dir.mktmpdir }
  let(:dump) { File.join(dir, "development.dump") }
  let(:calls) { [] }
  let(:admin) { instance_double(DatabaseBackup::Postgres) }
  let(:target) { instance_double(DatabaseBackup::Postgres) }

  before do
    File.write(dump, "PGDMP")
    allow(Rails.env).to receive(:development?).and_return(true)
    allow(ActiveRecord::Base.connection_db_config).to receive(:configuration_hash)
      .and_return({ adapter: "postgresql", database: "observatorio_governo_development" })
    allow(DatabaseBackup::Postgres).to receive(:from_config) { |_, database:| database == "postgres" ? admin : target }
    allow(target).to receive(:verify) { calls << :verify }
    allow(target).to receive(:restore) { calls << :restore }
    allow(admin).to receive(:execute) { |sql| calls << sql }
  end

  after { FileUtils.rm_rf(dir) }

  it "checks the dump, drops and recreates the development database, then restores into it" do
    expect(described_class.new(path: dump).run).to eq("observatorio_governo_development")

    expect(calls).to eq([ :verify,
                          %(DROP DATABASE IF EXISTS "observatorio_governo_development" WITH (FORCE)),
                          %(CREATE DATABASE "observatorio_governo_development"),
                          :restore ])
  end

  it "keeps the current database when the dump does not read back" do
    allow(target).to receive(:verify).and_raise(DatabaseBackup::Error, "pg_restore failed")

    expect { described_class.new(path: dump).run }.to raise_error(DatabaseBackup::Error, /pg_restore failed/)
    expect(admin).not_to have_received(:execute)
  end

  it "needs the dump to exist" do
    expect { described_class.new(path: File.join(dir, "missing.dump")).run }
      .to raise_error(DatabaseBackup::Error, /bin\/download_dump/)
  end

  it "refuses to run outside development" do
    allow(Rails.env).to receive(:development?).and_return(false)

    expect { described_class.new(path: dump).run }.to raise_error(DatabaseBackup::Error, /development environment/)
    expect(admin).not_to have_received(:execute)
  end
end
