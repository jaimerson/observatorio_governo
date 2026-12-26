# AI summaries by hand (docs/ai_summaries.md). Rake is not a web request, so calling Claude here is fine.
namespace :ai_summaries do
  desc "Print sample summaries without saving them, to review the prompt (IDS=1,2 or LIMIT=n, default 3)"
  task sample: :environment do
    abort "Set ANTHROPIC_API_KEY" unless Claude::Client.configured?

    ids = ENV["IDS"].to_s.split(",")
    active = Deputy.active
    deputies = ids.any? ? active.where(id: ids) : active.order(Arel.sql("RANDOM()")).limit(Integer(ENV["LIMIT"] || 3))
    client = Claude::Client.new
    model = Claude::Client.model
    costs = []
    deputies.each do |deputy|
      records = DeputySummaryInputQuery.call(deputy.id)
      puts "== #{deputy.id} #{deputy.name}"
      next puts "(no votes or bills to summarise)" unless records

      summary = client.summarize(records)
      summary.texts.each { |locale, text| puts "[#{locale}] #{text}" }
      cost = AiSummaryCost.usd(model: model, input_tokens: summary.input_tokens, output_tokens: summary.output_tokens)
      costs << cost if cost
      puts "tokens: #{summary.input_tokens} in, #{summary.output_tokens} out" \
           "#{format(' · US$ %.6f', cost) if cost}"
    rescue Claude::Rejected => e
      puts "(#{e.message})"
    end
    next puts "No cost projection: no price for #{model} (AiSummaryCost) or no summary was written." if costs.empty?

    count = Deputy.active.count
    ceiling = AiSummaryCost.monthly_ceiling(costs, deputies: count)
    puts format("\n%s: average US$ %.6f per summary; at most US$ %.2f a month if all %d active deputies change daily.",
                model, costs.sum / costs.size, ceiling, count)
  end

  desc "Hide a deputy's summary and stop writing it: ai_summaries:hide[id]"
  task :hide, [ :id ] => :environment do |_, args|
    Deputy.find(args[:id]).update_columns(ai_summary_hidden: true)
  end

  desc "Show a hidden summary again: ai_summaries:show[id]"
  task :show, [ :id ] => :environment do |_, args|
    Deputy.find(args[:id]).update_columns(ai_summary_hidden: false)
  end
end
