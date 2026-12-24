require "rails_helper"

RSpec.describe Tse::Client do
  let(:client) { described_class.new }
  let(:cdn) { "https://cdn.tse.jus.br/estatistica/sead/odsele" }
  let(:dir) { Dir.mktmpdir }

  after { FileUtils.rm_rf(dir) }

  def dataset(*urls) = { "resources" => urls.map { |url| { "url" => url } } }

  describe "#files" do
    it "lists each election's candidates and assets files from the portal, oldest first" do
      body = { "result" => { "results" => [
        dataset("#{cdn}/consulta_cand/consulta_cand_2022.zip", "#{cdn}/bem_candidato/bem_candidato_2022.zip",
                "#{cdn}/other/x.zip"),
        dataset("#{cdn}/bem_candidato/bem_candidato_2006.zip", "#{cdn}/consulta_cand/consulta_cand_2006.zip",
                "#{cdn}/consulta_cand/consulta_cand_2022.zip")
      ] } }
      stub = stub_request(:get, "https://dadosabertos.tse.jus.br/api/3/action/package_search")
             .with(query: { q: "candidatos", rows: 100, start: 0 }).to_return(body: body.to_json)

      files = client.files

      expect(stub).to have_been_requested
      expect(files.map { |f| [ f.year, f.kind ] })
        .to eq([ [ 2006, :assets ], [ 2006, :candidacies ], [ 2022, :assets ], [ 2022, :candidacies ] ])
      expect(files.last.url).to eq("#{cdn}/consulta_cand/consulta_cand_2022.zip")
    end

    it "asks for the next page until it has every dataset the portal counts" do
      first = { "result" => { "count" => 3, "results" => [ dataset("#{cdn}/bem_candidato/bem_candidato_2006.zip"),
                                                           dataset("#{cdn}/bem_candidato/bem_candidato_2010.zip") ] } }
      second = { "result" => { "count" => 3, "results" => [ dataset("#{cdn}/bem_candidato/bem_candidato_2014.zip") ] } }
      stub_request(:get, /package_search/).with(query: hash_including("start" => "0"))
                                          .to_return(body: first.to_json)
      later = stub_request(:get, /package_search/).with(query: hash_including("start" => "2"))
                                                  .to_return(body: second.to_json)

      expect(client.files.map(&:year)).to eq([ 2006, 2010, 2014 ])
      expect(later).to have_been_requested.once
    end

    it "ignores URLs that are not https on the TSE's own hosts" do
      body = { "result" => { "results" => [
        dataset("http://cdn.tse.jus.br/estatistica/sead/odsele/consulta_cand/consulta_cand_2022.zip",
                "https://evil.example/estatistica/sead/odsele/consulta_cand/consulta_cand_2018.zip", "not a url", nil)
      ] } }
      stub_request(:get, /package_search/).to_return(body: body.to_json)

      expect(client.files).to be_empty
    end

    it "raises Tse::Error when the portal is down or answers rubbish" do
      stub_request(:get, /package_search/).to_return(status: 503)
      expect { client.files }.to raise_error(Tse::Error, /HTTP 503/)

      stub_request(:get, /package_search/).to_return(body: "<html>")
      expect { client.files }.to raise_error(Tse::Error, /not JSON/)

      stub_request(:get, /package_search/).to_timeout
      expect { client.files }.to raise_error(Tse::Error, /dadosabertos/)
    end
  end

  describe "#modified_at" do
    it "reads Last-Modified from a HEAD request" do
      url = "#{cdn}/bem_candidato/bem_candidato_2022.zip"
      stub_request(:head, url).to_return(headers: { "Last-Modified" => "Wed, 23 Dec 2026 06:18:48 GMT" })

      expect(client.modified_at(url)).to eq(Time.utc(2026, 12, 23, 6, 18, 48))
    end

    it "is nil when the server does not say, and refuses other hosts without a request" do
      stub_request(:head, /cdn.tse/).to_return(status: 200)

      expect(client.modified_at("#{cdn}/x.zip")).to be_nil
      expect { client.modified_at("https://evil.example/x.zip") }.to raise_error(Tse::Error, /not a TSE/)
      expect(a_request(:any, /evil/)).not_to have_been_made
    end
  end

  describe "#download" do
    let(:url) { "#{cdn}/bem_candidato/bem_candidato_2022.zip" }
    let(:path) { File.join(dir, "file.zip") }

    it "writes the file and returns its Last-Modified" do
      stub_request(:get, url).to_return(body: "ZIPDATA", headers: { "Last-Modified" => "Wed, 23 Dec 2026 06:18:48 GMT" })

      expect(client.download(url, path)).to eq(Time.utc(2026, 12, 23, 6, 18, 48))
      expect(File.read(path)).to eq("ZIPDATA")
    end

    it "fails on an error status" do
      stub_request(:get, url).to_return(status: 404)

      expect { client.download(url, path) }.to raise_error(Tse::Error, /HTTP 404/)
    end

    it "fails when the body is shorter than Content-Length" do
      stub_request(:get, url).to_return(body: "ZIP", headers: { "Content-Length" => "100" })

      expect { client.download(url, path) }.to raise_error(Tse::Error, /3 of 100 bytes/)
    end
  end
end
