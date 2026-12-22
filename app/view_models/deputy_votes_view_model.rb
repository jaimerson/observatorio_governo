# A page of how a deputy voted, newest first, one vote per bill: a bill is voted on several times (the text,
# amendments, highlights) and only his latest vote on it is listed. Used by his card on the deputy page and the
# "load more" pages that follow it; built from the whitelisted request params (pagina). Reads only from our database.
class DeputyVotesViewModel
  PER_PAGE = 10
  MAX_PAGE = 1000
  # What a voting is about: its first bill, or the voting itself when it has none.
  SUBJECT = "COALESCE((SELECT MIN(vp.proposition_id) FROM voting_propositions vp " \
            "WHERE vp.voting_id = votings.id), -votings.id)".freeze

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

  def latest_per_subject
    deputy.votes.joins(:voting).select(Arel.sql("DISTINCT ON (#{SUBJECT}) votes.id"))
          .reorder(Arel.sql("#{SUBJECT}, votings.registered_at DESC, votings.id DESC"))
  end

  # One more than a page, to know whether there is a next one.
  def rows
    @rows ||= deputy.votes.where(id: latest_per_subject).newest_first.includes(voting: :propositions)
                    .offset((page - 1) * PER_PAGE).limit(PER_PAGE + 1).to_a
  end
end
