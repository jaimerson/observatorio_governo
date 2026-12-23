require "rails_helper"
require "rails/generators"
require "generators/data_migration/data_migration_generator"

RSpec.describe DataMigrationGenerator do
  let(:destination) { Dir.mktmpdir }

  after { FileUtils.rm_rf(destination) }

  def generate(*args)
    described_class.start(args, destination_root: destination)
    Dir[File.join(destination, "db/data/*.rb")]
  end

  it "creates a timestamped file with the camelized class" do
    files = generate("BackfillSlugs")

    expect(files.size).to eq 1
    expect(File.basename(files.first)).to match(/\A\d{14}_backfill_slugs\.rb\z/)
    content = File.read(files.first)
    expect(content).to include("class BackfillSlugs < DataMigration")
    expect(content).not_to include("inline!")
    expect(content).to include("queue jobs")
  end

  it "declares inline! with --inline" do
    content = File.read(generate("BackfillSlugs", "--inline").first)

    expect(content).to include("  inline!")
    expect(content).to include("Pure database work only")
  end

  it "generates a file DataMigrator accepts" do
    path = Pathname(generate("BackfillSlugs").first)

    expect(DataMigrator::FILE).to match(path.basename.to_s)
    expect(DataMigrator.new(path.dirname).pending.map(&:name)).to eq %w[backfill_slugs]
    expect { DataMigrator.new(path.dirname).pending.first.migration_class.new.up }.not_to raise_error
  end
end
