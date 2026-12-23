require "rails_helper"

RSpec.describe DatabaseBackup::Postgres do
  describe "#local?" do
    it "is true only for a server on this machine" do
      expect(described_class.new("postgres://u:p@127.0.0.1:5432/d")).to be_local
      expect(described_class.new("postgres://localhost/d")).to be_local
      expect(described_class.new("postgres://u:p@postgres:5432/observatorio_governo_production")).not_to be_local
      expect(described_class.new("postgres:///d")).not_to be_local
    end
  end

  it "passes credentials in the environment, never on a command line" do
    database = described_class.new("postgres://us%40er:p%2Fw@db.example:6543/name?sslmode=require")
    expect(database).to receive(:system).with(
      { "PGHOST" => "db.example", "PGPORT" => "6543", "PGDATABASE" => "name", "PGUSER" => "us@er",
        "PGPASSWORD" => "p/w", "PGSSLMODE" => "require" },
      "pg_dump", "--format=custom", "--no-owner", "--no-acl", "--file=/x/latest.dump"
    ).and_return(true)

    database.dump("/x/latest.dump")
  end

  it "raises when a tool fails, without echoing the credentials" do
    database = described_class.new("postgres://user:secret@127.0.0.1:1/missing")

    expect { database.dump("/nonexistent/dir/latest.dump") }
      .to raise_error(DatabaseBackup::Error, /pg_dump failed/) { |error| expect(error.message).not_to include("secret") }
  end
end
