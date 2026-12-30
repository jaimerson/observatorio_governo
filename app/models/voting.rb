# A voting held in the Câmara (GET /votacoes). Its bills are in `propositions`, shared with the bills
# deputies authored: a bill is one row however many votings or authors point at it.
class Voting < ApplicationRecord
  # A voting listed soon after it closed may have had its votes still coming in: they are fetched once more
  # after this long.
  RECHECK_VOTES_AFTER = 1.day

  has_many :voting_propositions, dependent: :delete_all
  has_many :propositions, through: :voting_propositions
  has_many :votes, dependent: :delete_all

  validates :external_id, :voted_on, :registered_at, presence: true
  # The id goes into a URL path: only the API's own shape ("2579088-31") is accepted.
  validates :external_id, format: { with: /\A\d+-\d+\z/ }

  scope :newest_first, -> { order(registered_at: :desc, id: :desc) }
  scope :in_month, ->(year, month) { where(voted_on: Date.new(year, month, 1)..Date.new(year, month, -1)) }
  # Votes never fetched, or fetched too soon after the voting to be final.
  scope :votes_pending, lambda {
    where("votes_fetched_at IS NULL OR (votes_fetched_at < registered_at + interval '1 day' AND registered_at < ?)",
          RECHECK_VOTES_AFTER.ago)
  }
  # Roll calls with votes of ours whose bills we have not fetched.
  scope :details_pending, lambda {
    where(detail_fetched_at: nil).where("EXISTS (SELECT 1 FROM votes WHERE votes.voting_id = votings.id)")
  }
  # Anything still to fetch, in one condition.
  scope :unfinished, -> { votes_pending.or(details_pending) }
  # The API lists more voters than we hold.
  scope :incomplete, -> { where("votes_total > (SELECT COUNT(*) FROM votes WHERE votes.voting_id = votings.id)") }
  # Read before we recorded who was missing.
  scope :voters_unrecorded, -> { where(votes_missing: nil).where.not(votes_total: nil) }
  # Some of the voters we did not have now exist, and none of the others is still to be fetched.
  scope :ready_to_refetch, lambda {
    where(<<~SQL.squish)
      cardinality(votings.votes_missing) > 0
      AND EXISTS (SELECT 1 FROM deputies d WHERE d.external_id = ANY(votings.votes_missing))
      AND NOT EXISTS (SELECT 1 FROM unknown_deputies u WHERE u.external_id = ANY(votings.votes_missing)
                       AND u.resolved_at IS NULL AND u.failed_at IS NULL AND u.failures = 0)
    SQL
  }
  # Not given up on during the last few hours (see VotingMonth::RETRY_FAILED_AFTER).
  scope :votes_not_failed_lately, lambda {
    where("votes_failed_at IS NULL OR votes_failed_at < ?", VotingMonth::RETRY_FAILED_AFTER.ago)
  }
  scope :detail_not_failed_lately, lambda {
    where("detail_failed_at IS NULL OR detail_failed_at < ?", VotingMonth::RETRY_FAILED_AFTER.ago)
  }
end
