require "rails_helper"

RSpec.describe "Site navigation", type: :request do
  it "links deputies, news, parties and propositions from the footer, not the header" do
    get root_path

    links = [ deputies_path, news_path, parties_path, propositions_path ]
    footer = response.parsed_body.at_css("footer").css("a").map { |a| a["href"] }
    header = response.parsed_body.at_css("header").css("a").map { |a| a["href"] }
    expect(footer).to include(*links)
    expect(header & links).to be_empty
  end
end
