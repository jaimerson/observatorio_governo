# One page of the home feed for a signed-in user: the tab (everything, or what they follow) and a keyset cursor
# ("<time>_<id>" of the last item shown), never an offset. Loads what the items are about in a few queries.
class FeedViewModel
  PER_PAGE = 20
  TABS = %w[todos seguindo].freeze

  Entry = Data.define(:item, :record, :deputies, :party)

  attr_reader :user

  def initialize(user, params = {})
    @user = user
    @tab_param = params[:aba].to_s
    @raw_cursor = params[:antes].to_s
    @cursor = parse(@raw_cursor)
  end

  def follows_anything? = @follows_anything ||= Follow.where(user_id: user.id).exists?

  # Following is the default once something is followed.
  def tab = TABS.include?(@tab_param) ? @tab_param : (follows_anything? ? "seguindo" : "todos")

  # The Turbo frame a page sits in: the frame asking for a page and the page's answer must agree.
  def frame_id(cursor = @raw_cursor)
    cursor.present? ? "feed_#{Digest::SHA256.hexdigest(cursor)[0, 16]}" : "feed_first"
  end

  def entries
    @entries ||= begin
      records = load_records
      items.filter_map { |item| entry(item, records) }
    end
  end

  # The cursor of the next page, or nil on the last one.
  def next_cursor
    return if page.size <= PER_PAGE

    last = items.last
    "#{last.occurred_at.utc.iso8601(6)}_#{last.id}"
  end

  private

  # nil for anything that isn't a time and an id the database can compare with.
  def parse(value)
    time, id = value.split("_", 2)
    return unless time && id

    time = Time.iso8601(time)
    id = Integer(id, 10)
    [ time, id ] if time.year.between?(1900, 9999) && id.between?(0, 2**62)
  rescue ArgumentError
    nil
  end

  def page
    @page ||= begin
      scope = tab == "seguindo" ? FeedItem.followed_by(user) : FeedItem.all
      scope = scope.where("(occurred_at, id) < (?, ?)", *@cursor) if @cursor
      scope.newest_first.limit(PER_PAGE + 1).to_a
    end
  end

  def items = page.first(PER_PAGE)

  def load_records
    ids = items.group_by(&:kind).transform_values { |list| list.map(&:subject_id) }
    {
      "vote" => Vote.where(id: ids["vote"]).includes(voting: :propositions).index_by(&:id),
      "expense" => Expense.where(id: ids["expense"]).index_by(&:id),
      "bill" => Proposition.where(id: ids["bill"]).index_by(&:id),
      "news" => NewsArticle.where(id: ids["news"], hidden_at: nil).index_by(&:id),
      # In alphabetical order, which the entries keep.
      deputies: Deputy.where(id: items.flat_map(&:deputy_ids)).includes(:state).order(Deputy::NAME_ORDER, :id)
                      .index_by(&:id),
      parties: Party.where(id: items.flat_map(&:party_ids)).index_by(&:id),
      links: DeputyNewsArticle.where(news_article_id: ids["news"], hidden_at: nil).group_by(&:news_article_id),
      party_links: PartyNewsArticle.where(news_article_id: ids["news"], hidden_at: nil).includes(:party)
                                   .group_by(&:news_article_id)
    }
  end

  # nil when what it was about is gone (the next refresh removes the item).
  def entry(item, records)
    record = records.fetch(item.kind)[item.subject_id] or return
    deputy_ids = item.deputy_ids
    party = records[:parties][item.party_ids.first]
    if item.kind == "news"
      # Only links nobody has hidden since the item was built.
      deputy_ids = records[:links].fetch(record.id, []).map(&:deputy_id)
      party = nil
      return if deputy_ids.empty? && records[:party_links].fetch(record.id, []).empty?
    end

    wanted = deputy_ids.to_set
    deputies = records[:deputies].values.select { |deputy| wanted.include?(deputy.id) }
    party ||= records[:party_links].fetch(record.id, []).first&.party if item.kind == "news" && deputies.empty?
    Entry.new(item, record, deputies, party)
  end
end
