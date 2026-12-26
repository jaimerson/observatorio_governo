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
