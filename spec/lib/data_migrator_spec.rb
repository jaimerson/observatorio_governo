require "rails_helper"

RSpec.describe DataMigrator do
  let(:dir) { Pathname(Dir.mktmpdir) }

  after { FileUtils.rm_rf(dir) }

  def write_migration(version, name, body, inline: false)
    File.write(dir.join("#{version}_#{name}.rb"), <<~RUBY)
      class #{name.camelize} < DataMigration
        #{'inline!' if inline}
        def up = #{body}
      end
    RUBY
  end

  it "runs pending migrations oldest first and records them" do
    write_migration("20300101000002", "second_one", "(DataMigratorSpec.ran << :second)")
    write_migration("20300101000001", "first_one", "(DataMigratorSpec.ran << :first)")
    stub_const("DataMigratorSpec", Class.new { def self.ran = (@ran ||= []) })

    expect(described_class.run(dir: dir)).to be true

    expect(DataMigratorSpec.ran).to eq %i[first second]
    expect(DataMigrator::Record.pluck(:version)).to contain_exactly("20300101000001", "20300101000002")
  end

  it "skips what already ran" do
    write_migration("20300101000001", "first_one", "raise 'must not run again'")
    DataMigrator::Record.create!(version: "20300101000001", ran_at: Time.current)

    expect(described_class.run(dir: dir)).to be true
  end

  it "reports a failure, leaves it pending and does not run later ones" do
    write_migration("20300101000001", "broken_one", "raise 'boom'")
    write_migration("20300101000002", "later_one", "(DataMigratorSpec.ran << :later)")
    stub_const("DataMigratorSpec", Class.new { def self.ran = (@ran ||= []) })
    allow(IssueReporter).to receive(:warn)

    expect(described_class.run(dir: dir)).to be false

    expect(IssueReporter).to have_received(:warn).with(/BrokenOne failed|broken_one failed/, anything)
    expect(DataMigratorSpec.ran).to be_empty
    expect(DataMigrator::Record.count).to eq 0
  end

  it "ignores files that are not named like migrations" do
    File.write(dir.join("notes.rb"), "raise 'not a migration'")

    expect(described_class.run(dir: dir)).to be true
  end

  it "has every migration in db/data loadable and named after its class" do
    described_class.new.pending.each do |entry|
      expect(entry.migration_class.new).to respond_to(:up)
    end
  end

  describe ".plan" do
    it "interleaves schema and data migrations by timestamp, schema first on a tie" do
      plan = described_class.plan(%w[20300101000001 20300101000003 20300101000004], %w[20300101000002 20300101000004])

      expect(plan).to eq [
        [ "20300101000001", :schema ], [ "20300101000002", :data ], [ "20300101000003", :schema ],
        [ "20300101000004", :schema ], [ "20300101000004", :data ]
      ]
    end
  end

  describe "#pending_inline" do
    it "lists only the migrations that declare inline!" do
      write_migration("20300101000001", "plain_one", "nil")
      write_migration("20300101000002", "inline_one", "nil", inline: true)

      expect(described_class.new(dir).pending_inline.map(&:version)).to eq %w[20300101000002]
    end
  end

  describe "when the data_migrations table does not exist yet" do
    it "lists everything as pending instead of failing (db:migrate:with_data starts before the table)" do
      write_migration("20300101000002", "inline_one", "nil", inline: true)
      ActiveRecord::Base.connection.drop_table(:data_migrations)

      expect(described_class.new(dir).pending_inline.map(&:version)).to eq %w[20300101000002]
      expect(described_class.new(dir).ran?(described_class.new(dir).pending.first)).to be false
    end
  end

  describe "#run_one" do
    it "raises when strict, so a failing inline migration stops the deploy" do
      write_migration("20300101000001", "inline_broken", "raise 'boom'", inline: true)
      entry = described_class.new(dir).pending.first

      expect { described_class.new(dir).run_one(entry, strict: true) }.to raise_error("boom")
      expect(DataMigrator::Record.count).to eq 0
    end
  end
end
