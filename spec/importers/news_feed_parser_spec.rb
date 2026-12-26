require "rails_helper"

RSpec.describe NewsFeedParser do
  it "reads RSS items, keeping plain text only and dropping items without a usable link or title" do
    first, second = described_class.parse(news_fixture("rss.xml"))

    expect(first).to have_attributes(
      url: "https://example.com/politica/projeto?id=7",
      title: "Deputada Fulana de Teste (XYZ-SP) apresenta projeto",
      description: "Resumo curto Texto da matéria & mais.",
      published_at: Time.zone.parse("2026-12-26 11:32:22 -0300")
    )
    expect(second).to have_attributes(title: "Sem data e sem resumo", description: nil, published_at: nil)
    expect(described_class.parse(news_fixture("rss.xml")).size).to eq(2)
  end

  it "reads Atom entries in another encoding" do
    item = described_class.parse(news_fixture("atom.xml")).sole

    expect(item).to have_attributes(url: "https://example.com/noticia/1", title: "Comissão aprova relatório",
                                    description: "Sessão de teste")
  end

  it "cuts a description that holds the whole article" do
    body = "<rss><channel><item><title>t</title><link>https://example.com/a</link>" \
           "<description>#{'palavra ' * 1_000}</description></item></channel></rss>"

    expect(described_class.parse(body).sole.description.length).to eq(described_class::DESCRIPTION_LENGTH)
  end

  it "refuses a DTD, so no entity is ever expanded or fetched" do
    body = '<?xml version="1.0"?><!DOCTYPE rss [<!ENTITY x SYSTEM "file:///etc/passwd">]>' \
           "<rss><channel><item><title>&x;</title><link>https://example.com/a</link></item></channel></rss>"

    expect { described_class.parse(body) }.to raise_error(News::Error, /DTD/)
  end

  it "refuses what is not a feed" do
    expect { described_class.parse("<!DOCTYPE html><html></html>") }.to raise_error(News::Error)
    expect { described_class.parse("<html><body/></html>") }.to raise_error(News::Error, /not an RSS/)
    expect { described_class.parse("<rss><channel>") }.to raise_error(News::Error, /invalid XML/)
  end
end
