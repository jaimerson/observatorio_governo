# Correcting what NewsClassification decided (docs/news.md).
namespace :news do
  # The links of the article at URL: DEPUTY=<Câmara id> or PARTY=<identifier> narrows it to one, else the article.
  set_hidden = lambda do |time|
    article = NewsArticle.find_by(url: ENV.fetch("URL")) or abort "no article with that URL"
    records =
      if ENV["DEPUTY"]
        DeputyNewsArticle.where(news_article: article, deputy: Deputy.find_by!(external_id: ENV["DEPUTY"]))
      elsif ENV["PARTY"]
        PartyNewsArticle.where(news_article: article, party: Party.find_by!(identifier: ENV["PARTY"]))
      else
        NewsArticle.where(id: article.id)
      end
    abort "that article has no such link" if records.update_all(hidden_at: time, updated_at: Time.current).zero?

    puts time ? "hidden" : "shown again"
  end

  desc "Hide a wrong article or link: URL=... [DEPUTY=id | PARTY=identifier]"
  task hide: :environment do
    set_hidden.call(Time.current)
  end

  desc "Undo news:hide: URL=... [DEPUTY=id | PARTY=identifier]"
  task unhide: :environment do
    set_hidden.call(nil)
  end

  desc "Classify every stored article again (after the rules change); queued for Sidekiq"
  task reclassify: :environment do
    NewsArticle.update_all(classified_at: nil)
    NewsArticle.ids.each { |id| ClassifyNewsArticleJob.perform_later(id) }
  end

  desc "Precision and recall of the classifier on the labelled articles (data/news_evaluation)"
  task evaluate: :environment do
    puts "classifier #{NewsClassification::VERSION}"
    format = "%-14s %-12s %6s %6s %10s %8s %6s %8s"
    puts format % %w[sample group links right precision expected found recall]
    percent = ->(value) { value ? "#{(value * 100).round}%" : "-" }
    NewsEvaluation.new.scores.each do |(sample, group), s|
      puts format % [ sample, group, s.links, s.right, percent.(s.precision), s.expected, s.found, percent.(s.recall) ]
    end
  end
end
