# Writes a deputy's AI summary when the records it is written from have changed (docs/ai_summaries.md).
module AiSummaryGenerator
  module_function

  # Makes at most one API call. Returns :generated, or why there was nothing to do.
  def call(deputy, client: Claude::Client.new)
    return :hidden if deputy.ai_summary_hidden?

    records = DeputySummaryInputQuery.call(deputy.id)
    return :no_records unless records

    digest = digest_of(records)
    return :unchanged if digest == deputy.ai_summary_input_digest

    summary = client.summarize(records)
    deputy.update_columns(ai_summary: summary.texts, ai_summary_generated_at: Time.current,
                          ai_summary_input_digest: digest, ai_summary_input_tokens: summary.input_tokens,
                          ai_summary_output_tokens: summary.output_tokens)
    :generated
  end

  # A new prompt or model also makes every summary out of date.
  def digest_of(records)
    Digest::SHA256.hexdigest([ Claude::Client.model, Claude::Client::SYSTEM, records.to_json ].join("\n"))
  end
end
