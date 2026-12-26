# Fills feed_items from our own tables, in SQL. Idempotent. `since`: only what changed from then on (nil = everything
# inside the retention window). Also removes what is gone: expenses are replaced when their month is refetched, news
# can be hidden, and old items age out.
#
# A party is the one the deputy was in on the date of the event (party_memberships, under any of the party's ids);
# when the history doesn't say, the item matches no party.
class FeedBuilder
  def self.call(since: nil, now: Time.current) = new(since, now).call

  def initialize(since, now)
    @since = since
    @binds = { since: since, from: now - FeedItem::RETENTION, now: now }
  end

  def call
    FeedItem.transaction do
      %i[votes expenses bills news].each { |source| insert(send(source)) }
      prune
    end
  end

  private

  # { the Câmara's party id, current or former => our party }
  def party_ids_sql
    pairs = Party.all.flat_map { |party| party.all_external_ids.map { |id| "(#{Integer(id)}, #{Integer(party.id)})" } }
    pairs.any? ? "VALUES #{pairs.join(', ')}" : "SELECT 0, 0::bigint WHERE false"
  end

  # The party of `deputy` on `day`, as one of our ids.
  def party_on(deputy, day)
    "(SELECT pk.party_id FROM party_memberships pm JOIN party_keys pk ON pk.external_id = pm.party_external_id " \
    "WHERE pm.deputy_id = #{deputy} AND #{day} BETWEEN pm.started_on AND pm.ended_on LIMIT 1)"
  end

  def changed(condition) = @since ? "AND (#{condition})" : ""

  def votes
    <<~SQL
      SELECT 'vote', v.id, COALESCE(v.registered_at, vt.registered_at), ARRAY[v.deputy_id],
             array_remove(ARRAY[#{party_on('v.deputy_id', 'vt.voted_on')}], NULL), array_remove(ARRAY[d.state_id], NULL)
        FROM votes v JOIN votings vt ON vt.id = v.voting_id JOIN deputies d ON d.id = v.deputy_id
       WHERE COALESCE(v.registered_at, vt.registered_at) BETWEEN :from AND :now
             #{changed('vt.votes_fetched_at >= :since OR vt.detail_fetched_at >= :since')}
    SQL
  end

  def expenses
    day = "COALESCE(e.issued_on, make_date(m.year, m.month, 1))"
    <<~SQL
      SELECT 'expense', e.id, #{day} + interval '12 hours', ARRAY[m.deputy_id],
             array_remove(ARRAY[#{party_on('m.deputy_id', day)}], NULL), array_remove(ARRAY[d.state_id], NULL)
        FROM expenses e JOIN expense_months m ON m.id = e.expense_month_id JOIN deputies d ON d.id = m.deputy_id
       WHERE (m.year, m.month) >= (EXTRACT(year FROM :from::timestamp), EXTRACT(month FROM :from::timestamp))
             AND #{day} + interval '12 hours' BETWEEN :from AND :now
             #{changed('e.created_at >= :since')}
    SQL
  end

  def bills
    <<~SQL
      SELECT 'bill', p.id, p.presented_on + interval '12 hours', array_agg(DISTINCT a.deputy_id),
             array_remove(array_agg(DISTINCT #{party_on('a.deputy_id', 'p.presented_on')}), NULL),
             array_remove(array_agg(DISTINCT d.state_id), NULL)
        FROM propositions p
        JOIN proposition_authorships a ON a.proposition_id = p.id JOIN deputies d ON d.id = a.deputy_id
       WHERE p.type_code IN (:types) AND p.presented_on + interval '12 hours' BETWEEN :from AND :now
             #{changed('p.updated_at >= :since OR p.id IN (SELECT proposition_id FROM proposition_authorships ' \
                       'WHERE created_at >= :since)')}
       GROUP BY p.id
    SQL
  end

  # Articles with at least one link nobody has hidden.
  def news
    day = "n.published_at::date"
    <<~SQL
      SELECT 'news', n.id, n.published_at,
             COALESCE(array_agg(DISTINCT dn.deputy_id) FILTER (WHERE dn.deputy_id IS NOT NULL), '{}'),
             array_remove(array_agg(DISTINCT pn.party_id) || array_agg(DISTINCT #{party_on('dn.deputy_id', day)}), NULL),
             array_remove(array_agg(DISTINCT d.state_id), NULL)
        FROM news_articles n
        LEFT JOIN deputy_news_articles dn ON dn.news_article_id = n.id AND dn.hidden_at IS NULL
        LEFT JOIN deputies d ON d.id = dn.deputy_id
        LEFT JOIN party_news_articles pn ON pn.news_article_id = n.id AND pn.hidden_at IS NULL
       WHERE n.hidden_at IS NULL AND n.published_at BETWEEN :from AND :now
             AND (dn.id IS NOT NULL OR pn.id IS NOT NULL)
             #{changed('n.updated_at >= :since OR n.id IN (SELECT news_article_id FROM deputy_news_articles ' \
                       'WHERE updated_at >= :since UNION SELECT news_article_id FROM party_news_articles ' \
                       'WHERE updated_at >= :since)')}
       GROUP BY n.id
    SQL
  end

  def insert(select)
    execute(<<~SQL)
      WITH party_keys (external_id, party_id) AS (#{party_ids_sql})
      INSERT INTO feed_items (kind, subject_id, occurred_at, deputy_ids, party_ids, state_ids)
      #{select}
      ON CONFLICT (kind, subject_id) DO UPDATE SET occurred_at = EXCLUDED.occurred_at,
        deputy_ids = EXCLUDED.deputy_ids, party_ids = EXCLUDED.party_ids, state_ids = EXCLUDED.state_ids
      WHERE (feed_items.occurred_at, feed_items.deputy_ids, feed_items.party_ids, feed_items.state_ids)
        IS DISTINCT FROM (EXCLUDED.occurred_at, EXCLUDED.deputy_ids, EXCLUDED.party_ids, EXCLUDED.state_ids)
    SQL
  end

  def prune
    execute("DELETE FROM feed_items WHERE occurred_at < :from")
    { "vote" => "votes", "expense" => "expenses", "bill" => "propositions" }.each do |kind, table|
      execute("DELETE FROM feed_items f WHERE f.kind = '#{kind}' " \
              "AND NOT EXISTS (SELECT 1 FROM #{table} s WHERE s.id = f.subject_id)")
    end
    execute(<<~SQL)
      DELETE FROM feed_items f WHERE f.kind = 'news' AND NOT EXISTS (
        SELECT 1 FROM news_articles n WHERE n.id = f.subject_id AND n.hidden_at IS NULL AND (
          EXISTS (SELECT 1 FROM deputy_news_articles l WHERE l.news_article_id = n.id AND l.hidden_at IS NULL)
          OR EXISTS (SELECT 1 FROM party_news_articles l WHERE l.news_article_id = n.id AND l.hidden_at IS NULL)))
    SQL
  end

  def execute(sql)
    binds = @binds.merge(types: Proposition::PROJECT_TYPES)
    ActiveRecord::Base.connection.execute(ActiveRecord::Base.sanitize_sql_array([ sql, binds ]))
  end
end
