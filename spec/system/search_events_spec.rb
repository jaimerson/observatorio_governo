require "rails_helper"

# What Google Analytics is told about searches. gtag stands in for the real one, which only loads with consent.
RSpec.describe "Search events", type: :system do
  let!(:deputy) { create(:deputy, name: "Maria Silva") }

  before { Rails.application.config.x.rate_limit_store.clear }

  def open_page(path)
    visit path
    click_button "Recusar" if page.has_button?("Recusar", wait: 0)
    page.execute_script("window.events = []; window.gtag = (...args) => window.events.push(args)")
  end

  def events = page.evaluate_script("window.events.map(([, name, params]) => ({ name, ...params }))")

  def type_a_search
    fill_in "q", with: "maria"
    expect(page).to have_css("[role=option]", text: "Maria Silva")
  end

  it "reports the suggestion that was opened, without what was typed" do
    open_page(deputies_path)
    type_a_search

    find("[role=option]", text: "Maria Silva").click
    expect(page).to have_current_path(deputy_path(deputy))

    expect(events).to eq([ { "name" => "deputy_search", "outcome" => "selected", "results" => 1,
                             "deputy_id" => deputy.id, "position" => 1 } ])
  end

  it "reports a search given up, once" do
    open_page(deputies_path)
    type_a_search

    find("h1").click

    expect(page).to have_css("[role=listbox]", visible: :hidden)
    sleep 0.3 # the input's blur is handled 150ms later
    expect(events).to eq([ { "name" => "deputy_search", "outcome" => "abandoned", "results" => 1 } ])
  end

  it "reports a search sent with the button, then the result opened" do
    open_page(deputies_path)
    type_a_search

    click_button "Buscar"
    expect(page).to have_css("ul[data-controller=search-results]")
    find("ul[data-controller=search-results] a", text: "Maria Silva").click
    expect(page).to have_current_path(deputy_path(deputy))

    expect(events.map { |event| event.values_at("name", "outcome", "deputy_id", "position") })
      .to eq([ [ "deputy_search", "submitted", nil, nil ], [ "search_result_click", nil, deputy.id, 1 ] ])
  end
end
