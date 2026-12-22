# A page of how a deputy voted, newest first (his card on the deputy page and the "load more" pages that
# follow it), built from the whitelisted request params (pagina). Reads only from our database.
class DeputyVotesViewModel
  PER_PAGE = 10
  MAX_PAGE = 1000

  attr_reader :deputy

  def initialize(deputy, params = {})
    @deputy = deputy
    @page = params[:pagina].to_i.clamp(1, MAX_PAGE)
  end

  attr_reader :page

  def next_page = (page + 1 if more?)
  def more? = rows.size > PER_PAGE
  def votes = rows.first(PER_PAGE)

  # Older votings may still be on their way: the history is collected month by month.
  def history_complete? = VotingPlan.complete?

  # The bill a vote was about (the first, if several), or nil.
  def proposition_of(vote) = vote.voting.propositions.min_by(&:id)

  private

  # One more than a page, to know whether there is a next one.
  def rows
    @rows ||= deputy.votes.newest_first.includes(voting: :propositions)
                    .offset((page - 1) * PER_PAGE).limit(PER_PAGE + 1).to_a
  end
end
