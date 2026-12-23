# The list of bills that deputies voted on by name, the most recently presented first, optionally narrowed by a search
# (the bill's number like "PL 5/2024" or a word of its description). Built from the whitelisted params (q, pagina).
class PropositionsIndex
  attr_reader :query

  def initialize(params)
    @query = params[:q].to_s.strip.first(100)
    @page = params[:pagina]
  end

  def bills = @bills ||= Paginated.new(scope.order(presented_on: :desc, id: :desc), page: @page)
  def searching? = query.present?

  private

  def scope
    bills = Proposition.where(<<~SQL.squish)
      EXISTS (SELECT 1 FROM voting_propositions vp JOIN votes ON votes.voting_id = vp.voting_id
              WHERE vp.proposition_id = propositions.id)
    SQL
    return bills unless searching?

    like = "%#{Proposition.sanitize_sql_like(query)}%"
    bills.where("summary ILIKE :like OR CONCAT(type_code, ' ', number, '/', year) ILIKE :like", like: like)
  end
end
