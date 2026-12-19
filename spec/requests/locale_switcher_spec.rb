require "rails_helper"

RSpec.describe "Language switcher", type: :request do
  it "puts the header above the page content so the dropdown isn't covered by the home hero" do
    get root_path

    expect(response.body).to match(/<header class="relative z-40 /)
  end

  it "shows the current flag with a caret, and links to each language, replacing the old nav link" do
    get root_path

    expect(response.body).to include('data-controller="locale-switcher"', "▾")
    expect(response.body).to match(%r{<img[^>]+src="/assets/flags/br-[^"]+\.svg"}) # static files, not emoji (Windows can't render those)
    expect(response.body).to match(%r{<img[^>]+src="/assets/flags/us-[^"]+\.svg"})
    expect(response.body).not_to include("🇧🇷", "🇺🇸")
    expect(response.body).to include('href="/?locale=pt-BR"', 'href="/?locale=en"')
    expect(response.body).to include('aria-label="English (US)"', 'aria-label="Idioma: Português (Brasil)"')
    expect(response.body).not_to include(%(class="text-sm font-medium text-slate-600 hover:text-slate-900"))
  end

  it "marks the current language and labels itself in English" do
    get root_path(locale: "en")

    expect(response.body).to include('aria-label="Language: English (US)"', 'aria-current="true"')
    expect(response.body).to include('data-locale-switcher-current-value="en"')
  end

  it "keeps other query parameters when switching on the same page" do
    get deputies_path(q: "ana")

    expect(response.body).to include("/deputados?locale=en&amp;q=ana").or include("/deputados?q=ana&amp;locale=en")
  end

  it "keeps the language in links and in the search form once switched away from pt-BR" do
    get root_path(locale: "en")

    expect(response.body).to include('href="/?locale=en"') # the logo
    expect(response.body).to include('name="locale" value="en"')
    expect(response.body).to include("/deputados/sugestoes?locale=en")
  end

  it "adds no locale parameters in the default language" do
    get root_path

    expect(response.body).not_to include('name="locale"')
    expect(response.body).not_to include("sugestoes?locale")
  end
end
