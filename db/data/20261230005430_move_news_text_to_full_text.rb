# Runs after the rollout (`rails data:migrate`), with the new code live in web and Sidekiq,
# so it may queue jobs. Do not reindex: the search index is rebuilt at the end of every deploy.
# Must be idempotent.
#
# Headline-only articles used to keep their text in `description`; it now lives in `full_text`. The feeds' cache
# validators are forgotten too, so the next scheduled fetch reads every feed again and fills `full_text` for the
# articles with a summary that are still listed.
class MoveNewsTextToFullText < DataMigration
  def up
    moved = NewsArticle.where(headline_only: true).where.not(description: nil)
                       .update_all("full_text = COALESCE(full_text, description), description = NULL")
    NewsFeed.update_all(etag: nil, last_modified: nil)
    say "moved the text of #{moved} articles"
  end
end
