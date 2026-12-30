# How one nominal voting went: the totals, the split by party and every deputy's vote.
#
# We only hold the deputies in our database, so `complete?` says whether we have every vote the API lists
# (`votes_total`). "Absent" (a deputy in office that day by our records, with no vote recorded) is only worked
# out then: if some voters are missing from our data, a deputy without a vote row may well have voted.
# Everyone is listed under the party they were in on the day: a vote carries it, and for absent deputies (or a vote
# without it) it comes from their party history. A party the history doesn't cover is nil, never the current one.
class VotingResults
  YES = "Sim".freeze
  NO = "Não".freeze

  Totals = Data.define(:yes, :no, :other, :absent) do
    def total = yes + no + other + absent
  end
  Row = Data.define(:deputy, :party, :kind, :choice) # kind: :yes, :no, :other, :absent

  attr_reader :voting

  # Results of several votings with the same few queries (votes, and who was in office on the days involved),
  # instead of a handful of queries per voting.
  def self.batch(votings)
    return [] if votings.empty?

    votes = Vote.where(voting_id: votings.map(&:id)).includes(:deputy).group_by(&:voting_id)
    periods = periods_between(votings.map(&:voted_on).min, votings.map(&:voted_on).max)
    memberships = memberships_of(votes.values.flatten.reject(&:party_code).map(&:deputy_id) + periods.map(&:deputy_id))
    votings.map do |voting|
      new(voting, votes: votes.fetch(voting.id, []), periods: periods, memberships: memberships)
    end
  end

  def self.periods_between(from, to)
    OfficePeriod.where("started_on <= :to AND (ended_on IS NULL OR ended_on >= :from)", from: from, to: to)
                .includes(:deputy).to_a
  end

  def self.memberships_of(deputy_ids)
    PartyMembership.where(deputy_id: deputy_ids.uniq).to_a.group_by(&:deputy_id)
  end

  def initialize(voting, votes: nil, periods: nil, memberships: nil)
    @voting = voting
    @votes = votes
    @periods = periods
    @memberships = memberships
  end

  # Every vote the API lists is among ours.
  def complete? = !voting.votes_total.nil? && votes.size == voting.votes_total

  def totals = @totals ||= tally(rows)

  # Party code => Totals, biggest party first.
  def parties
    @parties ||= rows.group_by(&:party).transform_values { |list| tally(list) }
                     .sort_by { |code, totals| [ -totals.total, code.to_s ] }.to_h
  end

  # Everyone, by name.
  def rows
    @rows ||= (voters + absentees).sort_by { |row| row.deputy.name.to_s.downcase }
  end

  private

  def votes = @votes ||= voting.votes.includes(:deputy).to_a
  def periods = @periods ||= self.class.periods_between(voting.voted_on, voting.voted_on)

  def voters
    votes.map do |vote|
      kind = { YES => :yes, NO => :no }.fetch(vote.choice, :other)
      Row.new(vote.deputy, vote.party_code || party_of(vote.deputy_id), kind, vote.choice)
    end
  end

  def absentees
    return [] unless complete?

    day = voting.voted_on
    voted = votes.to_set(&:deputy_id)
    periods.select { |period| period.started_on <= day && (period.ended_on.nil? || period.ended_on >= day) }
           .map(&:deputy).uniq.reject { |deputy| voted.include?(deputy.id) }
           .map { |deputy| Row.new(deputy, party_of(deputy.id), :absent, nil) }
  end

  def memberships
    @memberships ||= self.class.memberships_of(votes.map(&:deputy_id) + periods.map(&:deputy_id))
  end

  def party_of(deputy_id)
    day = voting.voted_on
    memberships.fetch(deputy_id, []).find { |m| day.between?(m.started_on, m.ended_on) }&.party_identifier
  end

  def tally(list)
    counts = list.map(&:kind).tally
    Totals.new(counts.fetch(:yes, 0), counts.fetch(:no, 0), counts.fetch(:other, 0), counts.fetch(:absent, 0))
  end
end
