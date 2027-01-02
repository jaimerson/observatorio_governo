# One page of the home feed for a signed-in user: the tab (everything, or what they follow, plus all the news).
# The kinds take turns (spending, news, votes, bills), newest first within each, so a kind that is far more frequent
# or fresher than the others does not push them off the page. Each kind has its own keyset position, never an offset:
# the cursor is "<kind>_<time>_<id>" of the last item shown of each kind, joined by commas.
class FeedViewModel
  PER_PAGE = 20
  TABS = %w[todos seguindo].freeze
  TURNS = %w[expense news vote bill].freeze

  Entry = Data.define(:item, :record, :deputies, :party, :reason)

  attr_reader :user

  def initialize(user, params = {})
    @user = user
    @tab_param = params[:aba].to_s
    @state_param = params[:uf].to_s.upcase
    @source_param = params[:fonte].to_s
    @raw_cursor = params[:antes].to_s
    @cursors = @raw_cursor.split(",").first(TURNS.size).filter_map { |part| parse(part) }.to_h
  end

  def follows_anything? = followed.any?

  def states = @states ||= State.order(:abbreviation).to_a

  # The state the "everything" tab is narrowed to, or nil.
  def state
    return @state if defined?(@state)

    @state = (states.find { |state| state.abbreviation == @state_param } if tab == "todos" && !source)
  end

  # The outlet whose news alone is shown, or nil.
  def source
    return @source if defined?(@source)

    @source = NewsSource.find(@source_param)
  end

  # What the next page has to keep.
  def query = { aba: tab, uf: state&.abbreviation, fonte: source&.key }.compact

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
    return if streams.values.sum(&:size) <= items.size

    last = items.group_by(&:kind).transform_values { |list| [ list.last.occurred_at, list.last.id ] }
    @cursors.merge(last).map { |kind, (time, id)| "#{kind}_#{time.utc.iso8601(6)}_#{id}" }.join(",")
  end

  private

  # [kind, [time, id]], or nil for anything that isn't a kind, a time and an id the database can compare with.
  def parse(value)
    kind, time, id = value.split("_", 3)
    return unless TURNS.include?(kind) && time && id

    time = Time.iso8601(time)
    id = Integer(id, 10)
    [ kind, [ time, id ] ] if time.year.between?(1900, 9999) && id.between?(0, 2**62)
  rescue ArgumentError
    nil
  end

  # { kind => its next items }, one more than a page could take. One statement for all the kinds.
  def streams
    @streams ||= begin
      # News belongs to no state yet, so a state filter leaves it out.
      kinds = state ? TURNS - [ "news" ] : TURNS
      kinds = [ "news" ] if source
      sql = kinds.map { |kind| "(#{stream(kind).to_sql})" }.join(" UNION ALL ")
      found = FeedItem.find_by_sql(sql).group_by(&:kind)
      TURNS.index_with { |kind| found.fetch(kind, []).sort_by { |item| [ item.occurred_at, item.id ] }.reverse }
    end
  end

  def stream(kind)
    scope = tab == "seguindo" && kind != "news" ? FeedItem.followed_by(followed) : FeedItem.all
    scope = scope.where(kind: kind)
    scope = scope.where(subject_id: NewsArticle.where(source_key: source.key).select(:id)) if source
    scope = scope.where("state_ids @> ARRAY[?]::bigint[]", state.id) if state
    scope = scope.where("(occurred_at, id) < (?, ?)", *@cursors[kind]) if @cursors[kind]
    scope.newest_first.limit(PER_PAGE + 1)
  end

  def items
    @items ||= begin
      queues = streams.values.map(&:dup)
      turns = queues.map(&:size).max
      Array.new(turns) { queues.filter_map(&:shift) }.flatten.first(PER_PAGE)
    end
  end

  def load_records
    ids = items.group_by(&:kind).transform_values { |list| list.map(&:subject_id) }
    {
      "vote" => Vote.where(id: ids["vote"]).includes(voting: :propositions).index_by(&:id),
      "expense" => Expense.where(id: ids["expense"]).includes(:expense_month).index_by(&:id),
      "bill" => Proposition.where(id: ids["bill"]).index_by(&:id),
      # Without full_text, which is never shown and can be long.
      "news" => NewsArticle.select(NewsArticle.column_names - [ "full_text" ]).where(id: ids["news"]).index_by(&:id),
      # In alphabetical order, which the entries keep.
      deputies: Deputy.where(id: items.flat_map(&:deputy_ids)).includes(:state).order(Deputy::NAME_ORDER, :id)
                      .index_by(&:id),
      parties: Party.where(id: items.flat_map(&:party_ids)).index_by(&:id)
    }
  end

  # Why an item is in the following tab, in words; nil in the other.
  def reason(item)
    return unless tab == "seguindo"
    return I18n.t("feed.why.news") if item.kind == "news"

    names = followed.flat_map do |follow|
      pairs = [ [ follow.deputy_id, item.deputy_ids ], [ follow.party_id, item.party_ids ],
                [ follow.state_id, item.state_ids ] ]
      next [] unless pairs.any? { |id, item_ids| item_ids.include?(id) }

      [ follow.party ? follow.party.identifier : follow.target.name ]
    end
    I18n.t("feed.why.follows", names: names.sort.to_sentence) if names.any?
  end

  def followed = @followed ||= Follow.where(user_id: user.id).eager_load(:deputy, :party, :state).to_a

  def followed_deputy_ids = @followed_deputy_ids ||= followed.filter_map(&:deputy_id).to_set

  # nil when what it was about is gone (the next refresh removes the item).
  def entry(item, records)
    record = records.fetch(item.kind)[item.subject_id] or return
    wanted = item.deputy_ids.to_set
    deputies = records[:deputies].values.select { |deputy| wanted.include?(deputy.id) }
    # The card names the first: in the following tab, someone followed, if one of them is.
    deputies = deputies.partition { |deputy| followed_deputy_ids.include?(deputy.id) }.flatten if tab == "seguindo"
    Entry.new(item, record, deputies, records[:parties][item.party_ids.first], reason(item))
  end
end
