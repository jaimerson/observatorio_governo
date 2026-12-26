require "rails_helper"

RSpec.describe "Search suggestions", type: :system do
  let!(:deputy) { create(:deputy, name: "Maria Silva") }

  # Request specs share this in-process store; suggestions are limited to 60 a minute.
  before { Rails.application.config.x.rate_limit_store.clear }

  def open_suggestions
    visit root_path
    fill_in "q", with: "maria"
    expect(page).to have_css("[role=option]", text: "Maria Silva")
  end

  it "opens the deputy when a suggestion is clicked" do
    open_suggestions
    find("[role=option]", text: "Maria Silva").click

    expect(page).to have_current_path(deputy_path(deputy))
  end

  # People rarely click in under 150ms: the input loses focus on mousedown, and the list used to close
  # (and swallow the click) before the button came up.
  it "opens the deputy when the mouse button is held a while before it is released" do
    open_suggestions
    x, y = page.evaluate_script(<<~JS)
      (() => { const r = document.querySelector("[role=option]").getBoundingClientRect(); return [r.x + r.width / 2, r.y + r.height / 2] })()
    JS
    mouse = page.driver.browser.mouse
    mouse.move(x: x, y: y)
    mouse.down
    sleep 0.5
    mouse.up

    expect(page).to have_current_path(deputy_path(deputy))
  end

  it "keeps the input focused while the list is used with the mouse" do
    open_suggestions
    find("[role=option]", text: "Maria Silva").hover

    expect(page).to have_css("#suggestions-list:not([hidden])")
    expect(page.evaluate_script("document.activeElement.name")).to eq "q"
  end

  describe "spelling variants", :search do
    let!(:variants) do
      [ create(:deputy, name: "Nikolas Ferreira"), create(:deputy, name: "Natália Bonavides") ].tap { refresh_search_index }
    end

    { "Nicolas" => "Nikolas Ferreira", "Nata" => "Natália Bonavides" }.each do |typed, name|
      it "suggests #{name} when #{typed} is typed" do
        visit root_path
        fill_in "q", with: typed

        expect(page).to have_css("[role=option]", text: name)
      end
    end
  end
end
