require "rails_helper"

# The rules against the labelled articles of data/news_evaluation: attaching a story to the wrong person is the
# mistake that matters, so no link may be wrong. Run `rails news:evaluate` for the figures.
RSpec.describe NewsEvaluation do
  subject(:evaluation) { described_class.new }

  it "makes no link the labels say is wrong" do
    expect(evaluation.wrong_links.map { |article, link| [ article["title"], link ] }).to eq([])
  end

  it "scores each sample by kind of name" do
    scores = evaluation.scores

    expect(scores.keys.map(&:first).uniq).to eq(%w[camara_text feed_summary])
    expect(scores[%w[feed_summary rare_name]]).to have_attributes(precision: 1.0)
  end
end
