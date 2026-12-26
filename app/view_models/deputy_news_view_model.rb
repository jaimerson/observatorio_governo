# The news page of a deputy, a page at a time. Reads only from our database.
class DeputyNewsViewModel
  attr_reader :deputy

  def initialize(deputy, params)
    @deputy = deputy
    @params = params
  end

  def articles = @articles ||= Paginated.new(NewsMentionsQuery.call(deputy), page: @params[:pagina])
end
