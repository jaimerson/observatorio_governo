require "rails_helper"

RSpec.describe DatabaseBackup::Storage do
  let(:client) { Aws::S3::Client.new(stub_responses: true, region: "sa-east-1") }
  let(:storage) { described_class.new(client: client) }
  let(:dir) { Dir.mktmpdir }
  let(:path) { File.join(dir, "development.dump") }
  let(:modified) { Time.utc(2026, 12, 1, 4, 30, 0) }

  after { FileUtils.rm_rf(dir) }

  describe "#download" do
    it "writes the file and stamps it with the object's Last-Modified" do
      client.stub_responses(:get_object, body: "PGDMP", last_modified: modified)

      expect(storage.download(path, bucket: "b")).to eq(:downloaded)

      expect(File.read(path)).to eq("PGDMP")
      expect(File.mtime(path)).to eq(modified)
      expect(Dir.children(dir)).to eq([ "development.dump" ])
    end

    it "asks only for a newer version and leaves the file alone on a 304" do
      File.write(path, "old")
      client.stub_responses(:get_object, "NotModified")
      asked = nil
      client.handle(step: :initialize) { |context| (asked = context.params).then { @handler.call(context) } }

      expect(storage.download(path, bucket: "b", newer_than: modified)).to eq(:not_modified)

      expect(asked[:if_modified_since]).to eq(modified)
      expect(File.read(path)).to eq("old")
      expect(Dir.children(dir)).to eq([ "development.dump" ])
    end

    it "keeps the previous file when the download fails" do
      File.write(path, "old")
      client.stub_responses(:get_object, "AccessDenied")

      expect { storage.download(path, bucket: "b") }.to raise_error(Aws::S3::Errors::AccessDenied)

      expect(File.read(path)).to eq("old")
      expect(Dir.children(dir)).to eq([ "development.dump" ])
    end
  end

  describe "#upload" do
    it "puts the file under latest.dump by default" do
      File.write(path, "PGDMP")
      puts_made = []
      client.handle(step: :initialize) do |context|
        puts_made << [ context.operation_name, context.params.slice(:bucket, :key) ]
        @handler.call(context)
      end

      storage.upload(path, bucket: "backups")

      expect(puts_made).to include([ :put_object, { bucket: "backups", key: "latest.dump" } ])
    end
  end
end
