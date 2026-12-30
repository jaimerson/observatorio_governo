require "rails_helper"

RSpec.describe "News", type: :request do
  def article(title, published_at, **attributes)
    NewsArticle.create!(source_key: "agencia-camara", url: "https://example.com/#{title.parameterize}", title: title,
                        published_at: published_at, **attributes)
  end

  def page = Nokogiri::HTML(response.body)
  def titles = page.css("main h2").map { _1.text.strip }

  it "lists the stored articles newest first, with outlet, summary and a safe link to the original" do
    article("Antiga", 2.days.ago)
    article("Nova", 1.hour.ago, description: "O resumo do feed…")

    get "/noticias"

    expect(titles).to eq([ "Nova", "Antiga" ])
    expect(page.css("main ul li").first.text).to include("Agência Câmara Notícias", "O resumo do feed…")
    expect(page.at_css("main h2 a")["href"]).to eq("https://example.com/nova")
    expect(page.at_css("main h2 a")["rel"]).to include("noopener")
  end

  it "never shows an article's full text" do
    article("Só título", 1.hour.ago, full_text: "Texto integral da matéria", headline_only: true)

    get "/noticias"

    expect(titles).to eq([ "Só título" ])
    expect(response.body).not_to include("Texto integral")
  end

  it "never shows the description of a headline-only article, even before its text is moved" do
    article("Só título", 1.hour.ago, description: "Texto ainda não movido", headline_only: true)

    get "/noticias"

    expect(response.body).not_to include("Texto ainda não movido")
  end

  it "continues after the last article shown, repeating none when new ones arrive" do
    time = 1.day.ago
    (NewsIndex::PER_PAGE + 2).times { |n| article("Matéria #{n}", time) } # same instant: the id decides

    get "/noticias"
    first = titles
    older = page.at_css("a[rel=next]")["href"]
    article("Recém-chegada", 1.minute.ago)
    get older

    expect(first.size).to eq(NewsIndex::PER_PAGE)
    expect(titles).to eq([ "Matéria 1", "Matéria 0" ])
    expect(page.at_css("a[rel=next]")).to be_nil
  end

  it "ignores a bad cursor and leaves out outlets no longer listed" do
    article("Listada", 1.hour.ago)
    article("De outro veículo", 1.hour.ago, source_key: "removido")

    get "/noticias", params: { antes: "1; DROP TABLE" }

    expect(titles).to eq([ "Listada" ])
  end

  it "says so when there is nothing, and is linked from every page" do
    get "/noticias"

    expect(response.body).to include(I18n.t("news.index.none"))
    expect(page.at_css("header a[href='/noticias']")).to be_present
  end
end
