# What the summaries cost, from the token counts the API reports (docs/ai_summaries.md).
module AiSummaryCost
  # US$ per million tokens, input and output, on Anthropic's list price as of December 2026 (Haiku 5.5: prompts up
  # to 100K tokens). Check https://claude.com/pricing before relying on it.
  PRICES = {
    "claude-haiku-5-5" => [ 0.10, 0.50 ],
    "claude-sonnet-5-6" => [ 2.00, 10.00 ],
    "claude-opus-5-6" => [ 4.00, 20.00 ]
  }.freeze
  DAYS_PER_MONTH = 30

  module_function

  # nil for a model whose price we don't have.
  def usd(model:, input_tokens:, output_tokens:)
    input, output = PRICES[model]
    ((input_tokens * input) + (output_tokens * output)) / 1_000_000.0 if input
  end

  # A ceiling: every one of `deputies` rewritten every day, at the average cost of the sample.
  def monthly_ceiling(costs, deputies:) = costs.sum / costs.size * deputies * DAYS_PER_MONTH
end
