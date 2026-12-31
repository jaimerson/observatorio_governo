# One event of the home feed (see the migration). Written only by FeedBuilder.
class FeedItem < ApplicationRecord
  KINDS = %w[vote expense bill news].freeze
  # How far back the feed goes.
  RETENTION = 12.months

  scope :newest_first, -> { order(occurred_at: :desc, id: :desc) }

  # Items about anything in `follows`: a deputy, or anybody who was in a followed party when it happened, or who sits
  # for a followed state. Only the kinds of target that are followed get a condition: an "overlaps nothing" one makes
  # the planner expect many more rows and pass over the array indexes.
  def self.followed_by(follows)
    clauses = %w[deputy party state].filter_map do |target|
      ids = follows.filter_map { |follow| follow.public_send("#{target}_id") }
      sanitize_sql_array([ "#{target}_ids && ARRAY[?]::bigint[]", ids ]) if ids.any?
    end
    clauses.any? ? where(clauses.join(" OR ")) : none
  end
end
