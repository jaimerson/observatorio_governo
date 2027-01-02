require "rails_helper"

RSpec.describe NewsFeedParser do
  it "reads RSS items, keeping plain text only and dropping items without a usable link or title" do
    first, second = described_class.parse(news_fixture("rss.xml"))

    expect(first).to have_attributes(
      url: "https://example.com/politica/projeto?id=7",
      title: "Deputada Fulana de Teste (XYZ-SP) apresenta projeto",
      summary: "Resumo curto Texto da matéria & mais.",
      published_at: Time.zone.parse("2026-12-26 11:32:22 -0300")
    )
    expect(second).to have_attributes(title: "Sem data e sem resumo", summary: nil, published_at: nil)
    expect(described_class.parse(news_fixture("rss.xml")).size).to eq(2)
  end

  it "reads Atom entries in another encoding" do
    item = described_class.parse(news_fixture("atom.xml")).sole

    expect(item).to have_attributes(url: "https://example.com/noticia/1", title: "Comissão aprova relatório",
                                    summary: "Sessão de teste")
  end

  def feed(item) = "<rss xmlns:content=\"http://purl.org/rss/1.0/modules/content/\"><channel><item><title>t</title>" \
                   "<link>https://example.com/a</link>#{item}</item></channel></rss>"

  def summary(item) = described_class.parse(feed(item)).sole.summary

  it "cuts a long summary between words, with an ellipsis" do
    result = summary("<description>#{'palavra ' * 100}</description>")

    expect(result.length).to be <= described_class::SUMMARY_LENGTH
    expect(result).to end_with("palavra…")
  end

  it "has no summary when the item only carries the article's text, wherever the feed puts it" do
    content = "<content:encoded><![CDATA[<p>Começo do texto.</p>]]></content:encoded>"

    expect(summary("<description/>#{content}")).to be_nil
    expect(summary("<description>#{'palavra ' * 200}</description>")).to be_nil
    expect(summary("<description>Resumo</description>#{content}")).to eq("Resumo")
  end

  it "keeps the article's text apart from the summary" do
    content = "<content:encoded><![CDATA[<p>#{'texto ' * 500}</p>]]></content:encoded>"
    item = described_class.parse(feed("<description>Resumo</description>#{content}")).sole

    expect(item.summary).to eq("Resumo")
    expect(item.body).to start_with("texto texto").and(have_attributes(length: 2_999))
  end

  it "does not take a picture's credit for the article's text" do
    media = '<media:content xmlns:media="http://search.yahoo.com/mrss/"><media:credit>Foto</media:credit></media:content>'

    expect(described_class.parse(feed("<description>Resumo</description>#{media}")).sole.body).to be_nil
  end

  def picture(item) = described_class.parse(feed(item)).sole.to_h.slice(:image_url, :image_credit).values

  it "takes the picture from the item's own element, with its credit when it has one" do
    media = '<media:content xmlns:media="http://search.yahoo.com/mrss/" url="https://example.com/a.jpg">' \
            "<media:credit>Fulana/Agência</media:credit></media:content>"

    expect(picture(media)).to eq([ "https://example.com/a.jpg", "Fulana/Agência" ])
    expect(picture("<imagem-destaque>https://example.com/b.jpg</imagem-destaque>"))
      .to eq([ "https://example.com/b.jpg", nil ])
  end

  it "takes the first picture of the article's markup and the credit beside it, never one of the description" do
    markup = '<div class="image-container"><div class="midia-creditos"><em>Beltrano / Câmara</em></div>' \
             '<div><img src="https://example.com/c.jpg"></div></div>'

    expect(picture("<content:encoded><![CDATA[#{markup}]]></content:encoded>"))
      .to eq([ "https://example.com/c.jpg", "Beltrano / Câmara" ])
    expect(picture('<description><![CDATA[<img src="https://example.com/pixel.gif">]]></description>'))
      .to eq([ nil, nil ])
  end

  it "drops the trailer WordPress adds" do
    expect(summary("<description>Texto. O post Um título apareceu primeiro em Intercept Brasil.</description>"))
      .to eq("Texto.")
  end

  it "drops Folha's trailer and reads the article's address out of its redirector" do
    body = "<rss><channel><item><title>t</title>" \
           "<link>https://redir.folha.com.br/redir/online/poder/rss091/*https://www1.folha.uol.com.br/a.shtml</link>" \
           "<description>Texto. Leia mais (12/29/2026 - 19h32)</description></item></channel></rss>"

    expect(described_class.parse(body).sole)
      .to have_attributes(url: "https://www1.folha.uol.com.br/a.shtml", summary: "Texto.")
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
