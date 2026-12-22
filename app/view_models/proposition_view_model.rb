# Everything a bill's page shows: the bill, who authored it (the deputies we have) and its roll-call votings.
class PropositionViewModel
  attr_reader :proposition

  def initialize(proposition)
    @proposition = proposition
  end

  def title
    [ proposition.type_code, [ proposition.number, proposition.year ].compact.join("/") ].compact_blank.join(" ")
  end
  def authors = @authors ||= proposition.deputies.includes(:party).order(:name).to_a

  # Unknown until its status has been fetched.
  def approved? = proposition.status_fetched_at ? Proposition::APPROVED.include?(proposition.status_code) : nil

  # The votings where deputies voted by name, newest first, each with its results.
  def votings
    @votings ||= proposition.votings.where("EXISTS (SELECT 1 FROM votes WHERE votes.voting_id = votings.id)")
                            .newest_first.map { |voting| VotingResults.new(voting) }
  end
end
