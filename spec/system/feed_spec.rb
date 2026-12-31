require "rails_helper"

RSpec.describe "The feed", type: :system do
  around do |example|
    OmniAuth.config.test_mode = true
    OmniAuth.config.mock_auth[:google_oauth2] = OmniAuth::AuthHash.new(
      provider: "google_oauth2", uid: "g-1", info: { name: "Ana", email: "ana@example.com", email_verified: true }
    )
    example.run
    OmniAuth.config.mock_auth.clear
    OmniAuth.config.test_mode = false
  end

  it "loads the next page when scrolled to" do
    allow(AuthSettings).to receive(:google?).and_return(true)
    deputy = create(:deputy)
    day = 1.day.ago.to_date
    month = deputy.expense_months.create!(year: day.year, month: day.month, fetched_at: Time.current)
    25.times { |n| month.expenses.create!(page: 1, issued_on: day, document_cents: 100, supplier_name: "Loja #{n}") }
    FeedBuilder.call

    visit login_path
    click_button "Continuar com o Google"
    visit root_path
    expect(page).to have_css("ol li", count: 20)

    page.execute_script("window.scrollTo(0, document.body.scrollHeight)")

    expect(page).to have_css("ol li", count: 25)
  end
end

RSpec.describe "The feed's content links", type: :system do
  around do |example|
    OmniAuth.config.test_mode = true
    OmniAuth.config.mock_auth[:google_oauth2] = OmniAuth::AuthHash.new(
      provider: "google_oauth2", uid: "g-1", info: { name: "Ana", email: "ana@example.com", email_verified: true }
    )
    example.run
    OmniAuth.config.mock_auth.clear
    OmniAuth.config.test_mode = false
  end

  before do
    allow(AuthSettings).to receive(:google?).and_return(true)
    visit login_path
    click_button "Continuar com o Google"
    visit root_path
    click_button "Recusar" if page.has_button?("Recusar", wait: 0)
  end

  it "are in a sidebar on wide screens" do
    page.current_window.resize_to(1280, 800)

    expect(page).to have_css("aside nav a", text: "Partidos")
    expect(page).to have_no_css("header summary[aria-label='Menu']")
  end

  it "are in the header's menu on narrow screens" do
    page.current_window.resize_to(390, 800)

    expect(page).to have_no_css("aside nav a")
    find("header summary[aria-label='Menu']").click
    within("header") { click_link "Partidos" }

    expect(page).to have_current_path(parties_path)
  end
end

RSpec.describe "Why a feed card is there", type: :system do
  around do |example|
    OmniAuth.config.test_mode = true
    OmniAuth.config.mock_auth[:google_oauth2] = OmniAuth::AuthHash.new(
      provider: "google_oauth2", uid: "g-1", info: { name: "Ana", email: "ana@example.com", email_verified: true }
    )
    example.run
    OmniAuth.config.mock_auth.clear
    OmniAuth.config.test_mode = false
  end

  it "opens on a click and closes on a click elsewhere or on scrolling" do
    allow(AuthSettings).to receive(:google?).and_return(true)
    8.times do |n|
      NewsArticle.create!(source_key: "agencia-camara", url: "https://example.org/#{n}", title: "Manchete #{n}",
                          published_at: n.minutes.ago)
    end
    deputy = create(:deputy)
    FeedBuilder.call
    visit login_path
    click_button "Continuar com o Google"
    user = User.sole
    user.give_follows_consent!
    Follow.add(user, deputy)
    page.current_window.resize_to(390, 700)
    visit root_path
    click_button "Recusar" if page.has_button?("Recusar", wait: 0)
    button = first("button[aria-label='Por que vejo isto']")
    tip = "[role=tooltip][data-open]"

    # On narrow screens the date wraps: the (i) must stay at the right, and its tooltip on the screen.
    [ 390, 320 ].each do |width|
      page.current_window.resize_to(width, 700)
      boxes = page.evaluate_script(<<~JS)
        [...document.querySelectorAll("article")].map(card => {
          const box = element => element.getBoundingClientRect()
          const [outer, button, tip] = [card, card.querySelector("button"), card.querySelector("[role=tooltip]")].map(box)
          return [Math.round(outer.right - button.right), Math.round(tip.left), Math.round(button.top - outer.top)]
        })
      JS
      boxes.each do |from_right, tip_left, from_top|
        expect(from_right).to be_between(0, 16), "(i) not at the right at #{width}px: #{boxes}"
        expect(tip_left).to be >= 0
        expect(from_top).to be <= 24
      end
    end
    page.current_window.resize_to(390, 700)

    button.click
    expect(page).to have_css(tip, count: 1)
    expect(button["aria-expanded"]).to eq("true")

    find("h1").click
    expect(page).to have_no_css(tip)

    button.click
    expect(page).to have_css(tip)
    page.execute_script("window.scrollBy(0, 200)")
    expect(page).to have_no_css(tip)
  end
end
