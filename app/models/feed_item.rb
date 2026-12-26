# One event of the home feed (see the migration). Written only by FeedBuilder.
class FeedItem < ApplicationRecord
  KINDS = %w[vote expense bill news].freeze
  # How far back the feed goes.
  RETENTION = 12.months

  scope :newest_first, -> { order(occurred_at: :desc, id: :desc) }

  # Items about anything the user follows: a deputy, or anybody who was in a followed party when it happened, or who
  # sits for a followed state.
  def self.followed_by(user)
    follows = Follow.where(user_id: user.id)
    where("deputy_ids && ARRAY[?]::bigint[] OR party_ids && ARRAY[?]::bigint[] OR state_ids && ARRAY[?]::bigint[]",
          follows.filter_map(&:deputy_id).presence || [ 0 ], follows.filter_map(&:party_id).presence || [ 0 ],
          follows.filter_map(&:state_id).presence || [ 0 ])
  end
end
