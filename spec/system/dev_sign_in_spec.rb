require "rails_helper"

# The development-only selector. The route is not drawn in test, so it is added for this spec alone.
RSpec.describe "Signing in as a sample user in development", type: :system do
  before do
    require Rails.root.join("dev/controllers/dev_sessions_controller")
    Rails.application.routes.disable_clear_and_finalize = true
    Rails.application.routes.draw { post "dev/entrar", to: "dev_sessions#create" }
    Rails.application.routes.disable_clear_and_finalize = false
    allow(AuthSettings).to receive(:dev_selector?).and_return(true)
    User.connection.execute(File.read(Rails.root.join("script/sample_users.sql")))
  end

  after do
    Object.send(:remove_const, :DevSessionsController)
    $LOADED_FEATURES.delete(Rails.root.join("dev/controllers/dev_sessions_controller.rb").to_s)
    Rails.application.reload_routes!
  end

  it "signs in with one click, landing on the home page" do
    visit login_path
    click_button "Bruno Exemplo (bruno@example.com)"

    expect(page).to have_css("h1", text: "Novidades")
    visit account_path
    expect(page).to have_text("bruno@example.com")
  end

  it "lists the device and signs out of it with the trash button" do
    visit login_path
    click_button "Bruno Exemplo (bruno@example.com)"
    expect(page).to have_css("h1", text: "Novidades")
    visit account_path
    expect(page).to have_text("Este dispositivo")

    find("button[aria-label^='Sair do dispositivo']").click
    expect(page).to have_link("Entrar")
  end

  it "has an account menu behind the initials, closing on a click outside, with sign out" do
    visit login_path
    click_button "Bruno Exemplo (bruno@example.com)"
    visit root_path
    expect(page).to have_no_link("Minha conta")

    find("summary", text: "BE").click
    expect(page).to have_link("Minha conta")
    find("h1").click
    expect(page).to have_no_link("Minha conta")

    find("summary", text: "BE").click
    click_button "Sair"
    expect(page).to have_link("Entrar")
  end
end
