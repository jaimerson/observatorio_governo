require "rails_helper"

RSpec.describe "The follow button", type: :system do
  around do |example|
    OmniAuth.config.test_mode = true
    OmniAuth.config.mock_auth[:google_oauth2] = OmniAuth::AuthHash.new(
      provider: "google_oauth2", uid: "g-1", info: { name: "Ana", email: "ana@example.com", email_verified: true }
    )
    example.run
    OmniAuth.config.mock_auth.clear
    OmniAuth.config.test_mode = false
  end

  it "takes a visitor through signing in and consent to a followed deputy, and back to unfollowed" do
    allow(AuthSettings).to receive(:google?).and_return(true)
    deputy = create(:deputy, name: "Maria Silva")
    visit deputy_path(deputy)

    click_link "Seguir"
    click_button "Continuar com o Google"
    click_button "Seguir"
    check "follows_consent"
    click_button "Concordar e seguir"

    click_button "Deixar de seguir"
    expect(page).to have_button("Seguir")
  end
end
