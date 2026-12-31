# Everything the deputy page shows when it first loads, from ONE SQL query (one round trip, no per-section
# queries): the deputy with the party, state and legislatures it links to, the first page of votes, the totals of
# the declared assets by election (the chart) and the figures of the statistics cards. Reads only from our database.
#
# It is the page's whole data layer, so a figure changes here and nowhere else. The rules are the ones the
# statistics have always followed (what counts as time in office, as spending of the current legislature, as a
# project, as approved), now in SQL: see spec/queries/deputy_page_query_spec.rb, which checks them case by case.
#
#   page = DeputyPageQuery.call(params[:id])      # raises ActiveRecord::RecordNotFound
#   page.deputy                                   # a Deputy, with party, state, ... loaded (never its CPF)
#   page.votes, page.more_votes                   # DeputyVotesViewModel::Line x PER_PAGE, and whether more exist
#   page.votes_history_complete                   # older votings may still be on their way
#   page.declarations                             # [Declaration] newest election first
#   page.stats                                    # what DeputyStatsDecorator turns into cards
class DeputyPageQuery
  Page = Data.define(:deputy, :votes, :more_votes, :votes_history_complete, :declarations, :stats, :followed)
  Declaration = Data.define(:election_year, :assets_total_cents)
  # The figures behind the statistics cards (DeputyStatsDecorator). Each is nil until what it needs is fetched, and
  # says how much of the history is in: the history arrives slowly (see ScheduleStatsBackfillJob).
  # `no_data`: the cards (:years, :spending) of a former deputy for which all was read and there is nothing.
  Stats = Data.define(:deputy, :legislature, :service, :spending, :bills, :no_data)

  # `days_complete`: the deputy's own history reaches back to his first legislature, so `days` is the whole time in
  # office; otherwise it is only what the history records (a lower bound).
  Service = Data.define(:days, :since, :terms, :days_complete)

  Spending = Data.define(:legislature_cents, :total_cents, :months_done, :months_expected, :all_done, :all_expected) do
    def complete? = months_done == months_expected
    def total_complete? = all_done == all_expected
  end

  # Bills authored or co-authored. `unchecked*` are bills whose status we don't know yet.
  # `approved` = became law + awaiting the Senate (the Câmara approved both).
  Bills = Data.define(:proposed, :proposed_total, :approved, :approved_total, :became_law, :awaiting_senate,
                      :unchecked, :unchecked_total) do
    def approved_complete? = unchecked.zero?
    def approved_total_complete? = unchecked_total.zero?
  end

  # Columns of the deputy that stay out: the CPF is never needed by a page (rule 7 of CLAUDE.md).
  LEFT_OUT = %w[cpf].freeze
  # The cota parlamentar data starts in 2009 (ExpensePlan::EARLIEST_YEAR).
  EARLIEST_DATE = Date.new(ExpensePlan::EARLIEST_YEAR, 1, 1)

  # Built on first use: it needs the table's columns, so not at boot (the image build precompiles with no database).
  def self.sql
    @sql ||= <<~SQL.freeze
    WITH
    cur AS (
      SELECT * FROM legislatures
       ORDER BY (starts_on <= :today AND ends_on >= :today) DESC, external_id DESC
       LIMIT 1
    ),
    periods AS (SELECT started_on, ended_on FROM office_periods WHERE deputy_id = :id),
    member_of AS (SELECT legislature_id FROM legislature_memberships WHERE deputy_id = :id),
    sat_in AS (
      SELECT l.id, l.starts_on, l.ends_on FROM legislatures l
       WHERE l.id IN (SELECT legislature_id FROM member_of)
          OR EXISTS (SELECT 1 FROM periods p WHERE p.started_on <= l.ends_on AND COALESCE(p.ended_on, :today) >= l.starts_on)
    ),
    months AS (
      SELECT DISTINCT m FROM (
        SELECT generate_series(date_trunc('month', started_on)::date,
                               date_trunc('month', LEAST(COALESCE(ended_on, :today), :today))::date, interval '1 month')::date AS m
          FROM periods
        UNION ALL
        SELECT generate_series(date_trunc('month', GREATEST(l.starts_on, :earliest))::date,
                               LEAST(l.ends_on, (SELECT MIN(started_on) - 1 FROM periods), :today), interval '1 month')::date
          FROM legislatures l WHERE l.id IN (SELECT legislature_id FROM member_of)
      ) series
      WHERE m >= :earliest
    ),
    fetched AS (
      SELECT year, month, total_cents FROM expense_months WHERE deputy_id = :id AND fetched_at IS NOT NULL
    ),
    months_here AS (
      SELECT m FROM months, cur
       WHERE m <= cur.ends_on AND (m + interval '1 month' - interval '1 day')::date >= cur.starts_on
    ),
    bills AS (
      SELECT count(*) AS proposed_total,
             count(*) FILTER (WHERE here) AS proposed,
             count(*) FILTER (WHERE status_code IN (:approved)) AS approved_total,
             count(*) FILTER (WHERE here AND status_code IN (:approved)) AS approved,
             count(*) FILTER (WHERE here AND status_code = :became_law) AS became_law,
             count(*) FILTER (WHERE here AND status_code = :awaiting_senate) AS awaiting_senate,
             count(*) FILTER (WHERE status_fetched_at IS NULL) AS unchecked_total,
             count(*) FILTER (WHERE here AND status_fetched_at IS NULL) AS unchecked
        FROM (
          SELECT p.status_code, p.status_fetched_at,
                 COALESCE(p.presented_on BETWEEN (SELECT starts_on FROM cur) AND (SELECT ends_on FROM cur), false) AS here
            FROM proposition_authorships a JOIN propositions p ON p.id = a.proposition_id
           WHERE a.deputy_id = :id AND p.type_code IN (:project_types)
        ) authored
    ),
    voted AS (
      SELECT DISTINCT ON (subject) subject, choice, voting_id, registered_at, voted_on, description
        FROM (
          SELECT v.choice, vt.id AS voting_id, vt.registered_at, vt.voted_on, vt.description,
                 COALESCE((SELECT MIN(vp.proposition_id) FROM voting_propositions vp WHERE vp.voting_id = vt.id), -vt.id) AS subject
            FROM votes v JOIN votings vt ON vt.id = v.voting_id
           WHERE v.deputy_id = :id
        ) all_votes
       ORDER BY subject, registered_at DESC, voting_id DESC
    ),
    vote_page AS (
      SELECT * FROM voted ORDER BY registered_at DESC, voting_id DESC LIMIT :votes_limit
    ),
    declared AS (
      SELECT DISTINCT ON (election_year) election_year, assets_total_cents FROM candidacies
       WHERE deputy_id = :id AND assets_total_cents IS NOT NULL
       ORDER BY election_year DESC, id DESC
    )
    SELECT #{(Deputy.column_names - LEFT_OUT).map { |name| "d.#{name}" }.join(", ")},
      (SELECT to_jsonb(p) FROM parties p WHERE p.id = d.party_id) AS party_json,
      (SELECT to_jsonb(s) FROM states s WHERE s.id = d.state_id) AS state_json,
      (SELECT to_jsonb(s) FROM states s WHERE s.id = d.birth_state_id) AS birth_state_json,
      (SELECT to_jsonb(l) FROM legislatures l WHERE l.id = d.legislature_id) AS legislature_json,
      (SELECT to_jsonb(p) FROM parties p WHERE p.leader_id = d.id LIMIT 1) AS led_party_json,
      (SELECT to_jsonb(cur) FROM cur) AS current_legislature_json,
      (SELECT COALESCE(jsonb_agg(jsonb_build_object(
          'choice', vp.choice, 'voted_on', vp.voted_on, 'description', vp.description,
          'bill', (SELECT jsonb_build_object('external_id', pr.external_id, 'type_code', pr.type_code,
                                             'number', pr.number, 'year', pr.year, 'summary', pr.summary)
                     FROM propositions pr WHERE pr.id = vp.subject)
        ) ORDER BY vp.registered_at DESC, vp.voting_id DESC), '[]'::jsonb) FROM vote_page vp) AS votes_json,
      (SELECT COALESCE(jsonb_agg(jsonb_build_object('election_year', election_year, 'assets_total_cents', assets_total_cents)
                                 ORDER BY election_year DESC), '[]'::jsonb) FROM declared) AS declarations_json,
      CASE WHEN EXISTS (SELECT 1 FROM periods) AND NOT EXISTS (SELECT 1 FROM legislatures WHERE members_fetched_at IS NULL)
        THEN jsonb_build_object(
          'days', (SELECT SUM(COALESCE(ended_on, :today) - started_on + 1) FROM periods),
          'since', LEAST((SELECT MIN(starts_on) FROM sat_in), (SELECT MIN(started_on) FROM periods)),
          'terms', (SELECT count(*) FROM sat_in),
          'days_complete', NOT EXISTS (SELECT 1 FROM sat_in)
                           OR (SELECT MIN(started_on) FROM periods) <= (SELECT ends_on FROM sat_in ORDER BY starts_on LIMIT 1))
      END AS service_json,
      -- Many old deputies' histories say nothing of when they served: once collected, show what there is.
      CASE WHEN EXISTS (SELECT 1 FROM periods)
             OR (d.backfill_completed_at IS NOT NULL AND EXISTS (SELECT 1 FROM fetched))
        THEN jsonb_build_object(
          'legislature_cents', (SELECT COALESCE(SUM(f.total_cents), 0) FROM months_here h
                                  JOIN fetched f ON f.year = EXTRACT(year FROM h.m) AND f.month = EXTRACT(month FROM h.m)),
          'total_cents', (SELECT COALESCE(SUM(f.total_cents), 0) FROM months mo
                            JOIN fetched f ON f.year = EXTRACT(year FROM mo.m) AND f.month = EXTRACT(month FROM mo.m)),
          'months_done', (SELECT count(*) FROM months_here h
                            JOIN fetched f ON f.year = EXTRACT(year FROM h.m) AND f.month = EXTRACT(month FROM h.m)),
          'months_expected', (SELECT count(*) FROM months_here),
          'all_done', (SELECT count(*) FROM months mo
                         JOIN fetched f ON f.year = EXTRACT(year FROM mo.m) AND f.month = EXTRACT(month FROM mo.m)),
          'all_expected', (SELECT count(*) FROM months))
      END AS spending_json,
      CASE WHEN d.propositions_fetched_at IS NOT NULL THEN (SELECT to_jsonb(bills) FROM bills) END AS bills_json,
      -- Whether an empty figure means there is nothing to show, not that we failed or have not finished reading.
      (d.history_fetched_at IS NOT NULL
        AND NOT EXISTS (SELECT 1 FROM legislatures WHERE members_fetched_at IS NULL)) AS history_known,
      EXISTS (SELECT 1 FROM expense_months WHERE deputy_id = :id AND failed_at IS NOT NULL) AS months_failed,
      EXISTS (SELECT 1 FROM follows f WHERE f.user_id = :user_id AND f.deputy_id = d.id) AS followed
    FROM deputies d
    WHERE d.id = :id
    SQL
  end

  # `user_id`: who is looking, when signed in, to know whether they follow the deputy.
  def self.call(id, today: Date.current, user_id: nil) = new(id, today, user_id).call

  def initialize(id, today, user_id = nil)
    @user_id = user_id
    @id = Integer(id.to_s[/\A\d+/] || -1)
    @today = today
  end

  # One more vote than a page, to know whether there is a next one.
  def call
    row = Deputy.find_by_sql([ self.class.sql, binds ]).first or raise ActiveRecord::RecordNotFound.new(nil, "Deputy")

    deputy = attach_associations(row)
    service, spending = service(row[:service_json]), spending(row[:spending_json])
    stats = Stats.new(deputy, current_legislature(row), service, spending, bills(row[:bills_json]),
                      no_data(row, service, spending))
    votes = row[:votes_json].map { |vote| line(vote) }
    Page.new(deputy: deputy, votes: votes.first(DeputyVotesViewModel::PER_PAGE),
             more_votes: votes.size > DeputyVotesViewModel::PER_PAGE,
             votes_history_complete: VotingPlan.complete?, # older votings may still be on their way (cached app-wide)
             declarations: row[:declarations_json].map { |d|
 Declaration.new(d["election_year"], d["assets_total_cents"]) },
             stats: stats, followed: row[:followed])
  end

  private

  def binds
    { id: @id, user_id: @user_id, today: @today, earliest: EARLIEST_DATE,
      votes_limit: DeputyVotesViewModel::PER_PAGE + 1,
      project_types: Proposition::PROJECT_TYPES, approved: Proposition::APPROVED, became_law: Proposition::BECAME_LAW,
      awaiting_senate: Proposition::AWAITING_SENATE }
  end

  def no_data(deputy, service, spending)
    return [] unless deputy.former? && deputy.backfill_completed_at && deputy[:history_known]

    keys = []
    keys << :years unless service
    keys << :spending unless deputy[:months_failed] || spending&.all_done&.positive?
    keys
  end

  # The deputy's own party, state... come with the row, so showing them runs no query.
  def attach_associations(deputy)
    { party: Party, state: State, birth_state: State, legislature: Legislature, led_party: Party }.each do |name, model|
      json = deputy[:"#{name}_json"]
      deputy.association(name).target = (model.instantiate(json) if json)
    end
    deputy
  end

  def current_legislature(row)
    (Legislature.instantiate(row[:current_legislature_json]) if row[:current_legislature_json])
  end

  def service(json)
    return unless json

    Service.new(days: json["days"], since: Date.parse(json["since"]), terms: json["terms"],
                             days_complete: json["days_complete"])
  end

  def spending(json)
    Spending.new(**json.symbolize_keys) if json
  end

  def bills(json)
    Bills.new(**json.symbolize_keys) if json
  end

  def line(vote)
    bill = vote["bill"]
    DeputyVotesViewModel::Line.new(choice: vote["choice"], voted_on: Date.parse(vote["voted_on"]),
                                   description: vote["description"], bill: (Proposition.instantiate(bill) if bill))
  end
end
