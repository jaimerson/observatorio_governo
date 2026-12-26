require "rails_helper"

RSpec.describe "A deputy's news", type: :request do
  include ActiveJob::TestHelper

  before { Rails.application.config.x.rate_limit_store.clear }

  let(:deputy) { create(:deputy) }

  def link(article, to: deputy, **attributes)
    DeputyNewsArticle.create!(deputy: to, news_article: article, score: 0.9, matched_text: to.name,
                              classifier_version: "rules-1", **attributes)
    article
  end

  it "shows headline, outlet, date and a link to the original on the deputy's page, and never the summary" do
    link(create(:news_article, title: "Projeto avança", description: "Resumo que não aparece",
                               published_at: Time.zone.parse("2026-12-20 10:00")))

    get deputy_path(deputy)

    expect(response.body).to include("Projeto avança", "G1", "20 de dezembro de 2026")
    link = response.body[%r{<a [^>]*href="https://example.com/noticia/\d+"[^>]*>}]
    expect(link).to include('rel="noopener nofollow"')
    expect(response.body).not_to include("Resumo que não aparece")
    expect(response.body).not_to include(deputy_news_index_path(deputy))
  end

  it "says so when there is none" do
    get deputy_path(deputy)

    expect(response.body).to include(I18n.t("news.none"))
  end

  it "leaves out hidden articles, hidden links and other deputies' news" do
    link(create(:news_article, title: "Artigo oculto", hidden_at: Time.current))
    link(create(:news_article, title: "Vínculo oculto"), hidden_at: Time.current)
    link(create(:news_article, title: "De outra pessoa"), to: create(:deputy))

    [ deputy_path(deputy), deputy_news_index_path(deputy) ].each do |path|
      get path
      expect(response.body).not_to include("Artigo oculto", "Vínculo oculto", "De outra pessoa")
    end
  end

  it "pages through them, newest first" do
    21.times { |i| link(create(:news_article, title: "Manchete #{i}.", published_at: i.hours.ago)) }

    get deputy_path(deputy)
    expect(response.body).to include("Manchete 0.", "Manchete 4.", deputy_news_index_path(deputy))
    expect(response.body).not_to include("Manchete 5.")

    get deputy_news_index_path(deputy, pagina: 2)
    expect(response.body).to include("Manchete 20.")
    expect(response.body).not_to include("Manchete 19.")
  end

  it "takes a report of a wrong link with only the ids, and stores nothing" do
    article = link(create(:news_article))
    get deputy_path(deputy)
    expect(response.body).to include(news_report_path(article.id))

    expect { post news_report_path(article.id), params: { deputy: deputy.id, note: "x" } }
      .to have_enqueued_job(ReportNewsLinkJob).with(article.id, "Deputy", deputy.id)
    expect(response).to redirect_to(deputy_news_index_path(deputy, avisado: 1))
    follow_redirect!
    expect(response.body).to include(I18n.t("news.reported"))
    expect(response.headers["Set-Cookie"]).to be_blank

    allow(IssueReporter).to receive(:warn)
    ReportNewsLinkJob.perform_now(article.id, "Deputy", deputy.id)
    expect(IssueReporter).to have_received(:warn).with(a_string_including(article.id.to_s), anything)
  end

  it "refuses a report about a link that doesn't exist, and too many of them" do
    article = create(:news_article)

    post news_report_path(article.id), params: { deputy: deputy.id }
    expect(response).to have_http_status(:not_found)

    link(article)
    6.times { post news_report_path(article.id), params: { deputy: deputy.id } }
    expect(response).to have_http_status(:too_many_requests)
  end

  it "can be hidden and shown again from the command line" do
    Rails.application.load_tasks unless Rake::Task.task_defined?("news:hide")
    article = link(create(:news_article))
    ENV["URL"] = article.url
    ENV["DEPUTY"] = deputy.external_id.to_s

    Rake::Task["news:hide"].execute
    expect(NewsMentionsQuery.call(deputy)).to be_empty

    Rake::Task["news:unhide"].execute
    expect(NewsMentionsQuery.call(deputy)).to eq([ article ])
  ensure
    ENV.delete("URL")
    ENV.delete("DEPUTY")
  end
end
