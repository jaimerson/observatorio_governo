require "rails_helper"

RSpec.describe "The header on a small screen", type: :system do
  before { page.current_window.resize_to(360, 740) }

  it "collapses the links into a menu that closes on a click outside" do
    visit root_path
    expect(page).to have_no_link("Proposições")

    find("summary[aria-label='Menu']").click
    expect(page).to have_link("Notícias")
    page.driver.browser.mouse.click(x: 20, y: 600) # below and left of the open menu
    expect(page).to have_no_link("Notícias")

    find("summary[aria-label='Menu']").click
    click_link "Proposições"
    expect(page).to have_current_path(propositions_path)
  end

  it "shows the links in a row, with no menu button, on a wide screen" do
    page.current_window.resize_to(1280, 900)
    visit root_path

    expect(page).to have_link("Proposições")
    expect(page).to have_no_css("summary[aria-label='Menu']")
  end
end
