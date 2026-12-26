# What the AI summary of a deputy is written from, in ONE SQL query, from our database only. Everything here is
# already public on the site: no CPF, supplier names or ids, birth data or contacts (CLAUDE.md, rule 7).
#
# Returns a JSON-ready Hash, or nil when there is no vote and no authored bill to talk about. It is also what tells
# whether a summary is out of date (AiSummaryGenerator), so it only holds what changes when the records do:
# spending appears only for calendar years with all twelve months fetched.
class DeputySummaryInputQuery
  # Both keep the request, and so its cost, small.
  SAMPLE = 10
  SUMMARY_CHARS = 250

  SQL = <<~SQL.freeze
    WITH
    authored AS (
      SELECT p.id, p.type_code, p.number, p.year, p.summary, p.status_description, p.status_code, p.presented_on
        FROM proposition_authorships a JOIN propositions p ON p.id = a.proposition_id
       WHERE a.deputy_id = :id AND p.type_code IN (:project_types)
    ),
    recent_bills AS (
      SELECT * FROM authored WHERE summary IS NOT NULL ORDER BY presented_on DESC NULLS LAST, id DESC LIMIT :sample
    ),
    recent_votes AS (
      SELECT v.choice, vt.id, vt.voted_on, vt.registered_at, vt.description,
             p.type_code, p.number, p.year, p.summary
        FROM votes v
        JOIN votings vt ON vt.id = v.voting_id
        JOIN LATERAL (SELECT pr.* FROM voting_propositions vp JOIN propositions pr ON pr.id = vp.proposition_id
                       WHERE vp.voting_id = vt.id AND pr.summary IS NOT NULL ORDER BY pr.id LIMIT 1) p ON true
       WHERE v.deputy_id = :id
       ORDER BY vt.registered_at DESC, vt.id DESC
       LIMIT :sample
    ),
    spending AS (
      SELECT year, SUM(total_cents) AS cents FROM expense_months
       WHERE deputy_id = :id AND fetched_at IS NOT NULL
       GROUP BY year HAVING count(*) = 12 ORDER BY year DESC LIMIT 4
    )
    SELECT jsonb_build_object(
      'name', COALESCE(d.electoral_name, d.name),
      'sex', d.sex,
      'party', (SELECT identifier FROM parties WHERE id = d.party_id),
      'state', (SELECT abbreviation FROM states WHERE id = d.state_id),
      'legislature', (SELECT external_id FROM legislatures WHERE id = d.legislature_id),
      'authored_bills_total', (SELECT count(*) FROM authored),
      'authored_bills_that_became_law', (SELECT count(*) FROM authored WHERE status_code = :became_law),
      'recent_authored_bills', (SELECT COALESCE(jsonb_agg(jsonb_build_object(
          'bill', concat(type_code, ' ', number, '/', year), 'summary', left(summary, :chars),
          'status', status_description) ORDER BY presented_on DESC NULLS LAST, id DESC), '[]'::jsonb)
        FROM recent_bills),
      'recent_votes', (SELECT COALESCE(jsonb_agg(jsonb_build_object(
          'date', voted_on, 'vote', choice, 'voting', left(description, :chars),
          'bill', concat(type_code, ' ', number, '/', year), 'bill_summary', left(summary, :chars))
          ORDER BY registered_at DESC, id DESC), '[]'::jsonb) FROM recent_votes),
      'spending_by_year_brl', (SELECT COALESCE(jsonb_agg(jsonb_build_object('year', year, 'total', cents / 100)
          ORDER BY year DESC), '[]'::jsonb) FROM spending)
    ) AS records
    FROM deputies d WHERE d.id = :id
  SQL

  def self.call(deputy_id)
    binds = { id: deputy_id, sample: SAMPLE, chars: SUMMARY_CHARS, project_types: Proposition::PROJECT_TYPES,
              became_law: Proposition::BECAME_LAW }
    records = Deputy.find_by_sql([ SQL, binds ]).first&.[](:records)
    records if records && (records["recent_votes"].any? || records["recent_authored_bills"].any?)
  end
end
