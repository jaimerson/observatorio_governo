# A reader's report of a wrong article link, as a warning for whoever runs the site (docs/news.md). A job, so the
# Sentry event carries nothing of the request that asked for it.
class ReportNewsLinkJob < ApplicationJob
  queue_as :default

  def perform(article_id, subject_type, subject_id)
    IssueReporter.warn("News link reported as wrong: article #{article_id}, #{subject_type.downcase} #{subject_id}",
                       fingerprint: [ "news-link-report", article_id.to_s, subject_type, subject_id.to_s ],
                       news_article_id: article_id, subject_type: subject_type, subject_id: subject_id)
  end
end
