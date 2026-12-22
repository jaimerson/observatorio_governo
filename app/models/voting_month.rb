# Progress of the votings of one month: asked for, listed, and every voting's votes fetched.
class VotingMonth < ApplicationRecord
  RETRY_FAILED_AFTER = 6.hours
  CLAIM_FOR = 2.hours

  validates :year, :month, presence: true

  # Looked up first: it is called for every voting, and create_or_find_by! would attempt (and fail) an insert each time.
  def self.for(year, month) = find_by(year: year, month: month) || create_or_find_by!(year: year, month: month)

  def first_day = Date.new(year, month, 1)
  def last_day = Date.new(year, month, -1)
  def votings = Voting.in_month(year, month)

  # Every voting of the month has its votes (or knows it has none). Only meaningful once listed.
  def complete? = listed_at.present? && !votings.unfinished.exists?

  # Marks a finished month done (this month never is: new votings keep coming).
  def settle!
    return if completed_at || !complete? || last_day >= Date.current.beginning_of_month

    update!(completed_at: Time.current)
  end
end
