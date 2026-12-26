require "rails_helper"

# Google is never contacted: the browser's requests to it are intercepted and answered here.
RSpec.describe "Google Analytics", type: :system do
  # What gtag.js would do that matters here: set its cookie.
  FAKE_GTAG = 'document.cookie = "_ga=GA1.1.1.1; path=/"'.freeze

  let(:google_requests) { [] }

  around do |example|
    config = Rails.application.config.x.analytics
    config.measurement_id = "G-TEST123"
    example.run
  ensure
    config.measurement_id = nil
  end

  before do
    browser = page.driver.browser
    browser.network.intercept
    browser.on(:request) do |request|
      if request.url.match?(/google|doubleclick/)
        google_requests << request.url
        request.respond(body: FAKE_GTAG, responseHeaders: { "Content-Type" => "text/javascript" })
      else
        request.continue
      end
    end
  end

  def browser_cookies = page.evaluate_script("document.cookie")
  def page_views = page.evaluate_script(<<~JS)
    Array.from(window.dataLayer || []).filter((a) => a[0] === "event" && a[1] === "page_view").map((a) => a[2])
  JS

  it "requests nothing from Google and stores no cookie before consent" do
    visit deputies_path(q: "maria")
    expect(page).to have_button("Aceitar")
    visit privacy_path

    expect(page).to have_css("h1", text: "Política de privacidade")
    expect(google_requests).to be_empty
    expect(browser_cookies).not_to include("_ga")
  end

  it "loads the tag once accepted, without search terms, and stops once withdrawn" do
    visit deputies_path(q: "maria")
    click_button "Aceitar"

    expect(page).to have_css("script[src*='gtag/js?id=G-TEST123']", visible: :all)
    expect(page).to have_no_button("Aceitar")
    expect(google_requests).to all(start_with("https://www.googletagmanager.com/gtag/js"))
    expect(page_views.map { |view| view["page_location"] }).to all(end_with("/deputados"))
    expect(page.evaluate_script("JSON.stringify(window.dataLayer.map((a) => Array.from(a)))")).not_to include("maria")
    expect(browser_cookies).to include("_ga=")

    # A Turbo visit (no full page load) counts too, with the previous page as the referrer.
    click_link "Política de privacidade", match: :first
    expect(page).to have_css("h1", text: "Política de privacidade")
    expect(page_views.last).to include("page_location" => end_with("/politica-de-privacidade"),
                                       "page_referrer" => end_with("/deputados"))

    visit cookies_policy_path
    click_button "Recusar os cookies opcionais"
    expect(page).to have_text("Você recusou")
    google_requests.clear
    visit root_path

    expect(page).to have_css("h1")
    expect(page).to have_no_css("script[src*='gtag']", visible: :all)
    expect(browser_cookies).not_to include("_ga")
    expect(google_requests).to be_empty
  end

  it "asks again, and does not track, someone who had only accepted the language cookie" do
    Rails.application.config.x.analytics.measurement_id = nil
    visit root_path
    click_button "Aceitar"
    expect(page).to have_no_button("Aceitar")

    Rails.application.config.x.analytics.measurement_id = "G-TEST123"
    visit root_path

    expect(page).to have_button("Aceitar")
    expect(google_requests).to be_empty
  end
end
