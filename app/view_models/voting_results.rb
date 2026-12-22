# How one nominal voting went: the totals, the split by party and every deputy's vote. "Absent" is a deputy
# who was in office that day (by our records of his mandate) and has no vote recorded; absent deputies are
# listed under their current party, the voters under the party they had when they voted.
class VotingResults
  YES = "Sim".freeze
  NO = "Não".freeze

  Totals = Data.define(:yes, :no, :other, :absent) do
    def total = yes + no + other + absent
    def self.empty = new(0, 0, 0, 0)
  end
  Row = Data.define(:deputy, :party, :kind, :choice) # kind: :yes, :no, :other, :absent

  attr_reader :voting

  def initialize(voting)
    @voting = voting
  end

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

  def voters
    voting.votes.includes(:deputy).map do |vote|
      kind = { YES => :yes, NO => :no }.fetch(vote.choice, :other)
      Row.new(vote.deputy, vote.party_code || vote.deputy.party&.identifier, kind, vote.choice)
    end
  end

  def absentees
    voted = voting.votes.select(:deputy_id)
    day = voting.voted_on
    in_office = OfficePeriod.where("started_on <= :day AND (ended_on IS NULL OR ended_on >= :day)", day: day)
    Deputy.where(id: in_office.select(:deputy_id)).where.not(id: voted).includes(:party).map do |deputy|
      Row.new(deputy, deputy.party&.identifier, :absent, nil)
    end
  end

  def tally(list)
    counts = list.map(&:kind).tally
    Totals.new(counts.fetch(:yes, 0), counts.fetch(:no, 0), counts.fetch(:other, 0), counts.fetch(:absent, 0))
  end
end
