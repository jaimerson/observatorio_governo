require "rails_helper"

RSpec.describe "AI summary on the deputy page", type: :request do
  let(:deputy) { create(:deputy, ai_summary: { "pt-BR" => "Resumo <b>teste</b>.", "en" => "Test summary." }) }

  before { Rails.application.config.x.rate_limit_store.clear }

  it "is labelled as AI-generated in the page's language, with a tooltip" do
    get deputy_path(deputy)
    expect(response.body).to include("Resumo &lt;b&gt;teste", "IA ✨", "gerado por inteligência artificial")

    get deputy_path(deputy, locale: "en")
    expect(response.body).to include("Test summary.", "AI ✨")
  end

  it "is not shown when hidden or missing" do
    deputy.update!(ai_summary_hidden: true)
    get deputy_path(deputy)
    expect(response.body).not_to include("summary-heading")

    get deputy_path(create(:deputy))
    expect(response.body).not_to include("summary-heading")
  end
end
