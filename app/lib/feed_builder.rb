# Fills feed_items from our own tables, in SQL. Idempotent. `since`: only what changed from then on (nil = everything
# inside the retention window). Also removes what is gone: expenses are replaced when their month is refetched, and old
# items age out.
#
# A party is the one the deputy was in on the date of the event (party_memberships, under any of the party's ids);
# when the history doesn't say, the item matches no party.
class FeedBuilder
  # A bill's moment: the time when we have it (stored in UTC, like occurred_at), else noon of its date.
  PRESENTED = "COALESCE(p.presented_at, p.presented_on + interval '12 hours')".freeze

  COLUMNS = "kind, subject_id, occurred_at, deputy_ids, party_ids, state_ids".freeze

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

  def changed(condition) = @since ? "AND (#{condition})" : ""

  def votes
    <<~SQL
      SELECT 'vote', v.id, COALESCE(v.registered_at, vt.registered_at), ARRAY[v.deputy_id],
             array_remove(ARRAY[r.party_id], NULL), array_remove(ARRAY[d.state_id], NULL)
        FROM votes v JOIN votings vt ON vt.id = v.voting_id JOIN deputies d ON d.id = v.deputy_id
        LEFT JOIN ranges r ON r.deputy_id = v.deputy_id AND vt.voted_on BETWEEN r.started_on AND r.ended_on
       WHERE COALESCE(v.registered_at, vt.registered_at) BETWEEN :from AND :now
             #{changed('vt.votes_fetched_at >= :since OR vt.detail_fetched_at >= :since')}
    SQL
  end

  def expenses
    day = "COALESCE(e.issued_on, make_date(m.year, m.month, 1))"
    # Documents only have a date. The made-up time of day (never shown) keeps one deputy's documents of a day from
    # sitting together in the feed. It starts at 03:00 UTC, midnight in Brasília, so that the date shown is theirs.
    at = "#{day} + make_interval(secs => 10800 + mod(e.id * 7919, 43200))"
    <<~SQL
      SELECT 'expense', e.id, #{at}, ARRAY[m.deputy_id],
             array_remove(ARRAY[r.party_id], NULL), array_remove(ARRAY[d.state_id], NULL)
        FROM expenses e JOIN expense_months m ON m.id = e.expense_month_id JOIN deputies d ON d.id = m.deputy_id
        LEFT JOIN ranges r ON r.deputy_id = m.deputy_id AND #{day} BETWEEN r.started_on AND r.ended_on
       WHERE (m.year, m.month) >= (EXTRACT(year FROM :from::timestamp), EXTRACT(month FROM :from::timestamp))
             AND #{at} BETWEEN :from AND :now
             #{changed('e.created_at >= :since')}
    SQL
  end

  def bills
    <<~SQL
      SELECT 'bill', p.id, #{PRESENTED}, array_agg(DISTINCT a.deputy_id),
             array_remove(array_agg(DISTINCT r.party_id), NULL),
             array_remove(array_agg(DISTINCT d.state_id), NULL)
        FROM propositions p
        JOIN proposition_authorships a ON a.proposition_id = p.id JOIN deputies d ON d.id = a.deputy_id
        LEFT JOIN ranges r ON r.deputy_id = a.deputy_id AND p.presented_on BETWEEN r.started_on AND r.ended_on
       WHERE p.type_code IN (:types) AND #{PRESENTED} BETWEEN :from AND :now
             #{changed('p.updated_at >= :since OR p.id IN (SELECT proposition_id FROM proposition_authorships ' \
                       'WHERE created_at >= :since)')}
       GROUP BY p.id
    SQL
  end

  # News is not matched to deputies or parties yet (#62), so it belongs to nobody: it shows under "everything" only.
  def news
    <<~SQL
      SELECT 'news', n.id, n.published_at, '{}'::bigint[], '{}'::bigint[], '{}'::bigint[]
        FROM news_articles n
       WHERE n.published_at BETWEEN :from AND :now AND n.source_key IN (:sources)
             #{changed('n.updated_at >= :since')}
    SQL
  end

  # Only new and changed items reach the insert: a conflicting row is locked, and so written to, even when nothing
  # in it changes. DISTINCT ON keeps one row per event should two party periods ever overlap.
  def insert(select)
    execute(<<~SQL)
      WITH party_keys (external_id, party_id) AS (#{party_ids_sql}),
      ranges AS (
        SELECT pm.deputy_id, pk.party_id, pm.started_on, pm.ended_on
          FROM party_memberships pm JOIN party_keys pk ON pk.external_id = pm.party_external_id
      )
      INSERT INTO feed_items (#{COLUMNS})
      SELECT DISTINCT ON (s.kind, s.subject_id) s.*
        FROM (#{select}) s (#{COLUMNS})
       WHERE NOT EXISTS (
         SELECT 1 FROM feed_items f
          WHERE f.kind = s.kind AND f.subject_id = s.subject_id
            AND (f.occurred_at, f.deputy_ids, f.party_ids, f.state_ids)
                IS NOT DISTINCT FROM
                (s.occurred_at, s.deputy_ids::bigint[], s.party_ids::bigint[], s.state_ids::bigint[]))
      ON CONFLICT (kind, subject_id) DO UPDATE SET occurred_at = EXCLUDED.occurred_at,
        deputy_ids = EXCLUDED.deputy_ids, party_ids = EXCLUDED.party_ids, state_ids = EXCLUDED.state_ids
    SQL
  end

  def prune
    execute("DELETE FROM feed_items WHERE occurred_at < :from")
    tables = { "vote" => "votes", "expense" => "expenses", "bill" => "propositions", "news" => "news_articles" }
    tables.each do |kind, table|
      execute("DELETE FROM feed_items f WHERE f.kind = '#{kind}' " \
              "AND NOT EXISTS (SELECT 1 FROM #{table} s WHERE s.id = f.subject_id)")
    end
    execute("DELETE FROM feed_items f USING news_articles n " \
            "WHERE f.kind = 'news' AND n.id = f.subject_id AND n.source_key NOT IN (:sources)")
  end

  def execute(sql)
    binds = @binds.merge(types: Proposition::PROJECT_TYPES, sources: NewsSource.all.map(&:key))
    ActiveRecord::Base.connection.execute(ActiveRecord::Base.sanitize_sql_array([ sql, binds ]))
  end
end
