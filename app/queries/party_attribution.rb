# What each party did, counted by the party the deputy was in on the date of each thing, not the one they are in now.
# Keys are the parties' identifiers in `parties`, which tells old namesakes apart ("PL*" is not today's "PL"), or
# the history's abbreviation for one we don't have; nil is what can't be attributed (the history doesn't cover
# that date), to be shown as such. Votes carry their own party at the time (Vote#party_code).
module PartyAttribution
  # A document without a date counts on the first day of its month.
  SPENT_ON = "COALESCE(expenses.issued_on, make_date(expense_months.year, expense_months.month, 1))".freeze
  SPENT_CENTS = "expenses.document_cents - expenses.disallowed_cents".freeze
  PARTY_KEY = Arel.sql("COALESCE(parties.identifier, party_memberships.party_identifier)")

  module_function

  # { identifier => cents spent }
  def spending_cents
    Expense.joins(:expense_month)
           .joins(join_memberships("expense_months.deputy_id", SPENT_ON))
           .group(PARTY_KEY)
           .sum("expenses.document_cents - expenses.disallowed_cents")
  end

  # { identifier => bills (projects) a member authored or co-authored, each counted once per party }
  def bills_count
    PropositionAuthorship.joins(:proposition).merge(Proposition.projects)
                         .joins(join_memberships("proposition_authorships.deputy_id", "propositions.presented_on"))
                         .group(PARTY_KEY)
                         .distinct.count(:proposition_id)
  end

  # Only the months that can hold a document dated from `from` on (one month of slack), so older months are never read;
  # the exact rule by date goes on top.
  def months_from(scope, from)
    first = from.prev_month
    scope.where("(expense_months.year, expense_months.month) >= (?, ?)", first.year, first.month)
         .where("#{SPENT_ON} >= ?", from)
  end

  # The spending dated from `from` on made by deputies while in this party: [cents, how many deputies].
  def party_spending(party, from:)
    cents, deputies = party_expenses(party, from: from)
      .pick(Arel.sql("SUM(#{SPENT_CENTS}), COUNT(DISTINCT expense_months.deputy_id)"))
    [ cents.to_i, deputies.to_i ]
  end

  # The same spending, broken down in one pass: { kinds: { kind => cents }, months: { [year, month] => cents },
  # deputies: { deputy_id => cents } }.
  def party_spending_breakdown(party, from:)
    rows = party_expenses(party, from: from)
           .group(Arel.sql("GROUPING SETS ((expenses.kind), (expense_months.year, expense_months.month), " \
                           "(expense_months.deputy_id))"))
           .pluck(Arel.sql("GROUPING(expenses.kind), GROUPING(expense_months.deputy_id), expenses.kind, " \
                           "expense_months.year, expense_months.month, expense_months.deputy_id, SUM(#{SPENT_CENTS})"))

    rows.each_with_object(kinds: {}, months: {}, deputies: {}) do |row, sums|
      not_by_kind, not_by_deputy, kind, year, month, deputy_id, cents = row
      if not_by_kind.zero? then sums[:kinds][kind] = cents.to_i
      elsif not_by_deputy.zero? then sums[:deputies][deputy_id] = cents.to_i
      else sums[:months][[ year, month ]] = cents.to_i
      end
    end
  end

  # The expense lines dated from `from` on of deputies while in this party.
  def party_expenses(party, from:)
    ids = party.all_external_ids
    members = PartyMembership.where(party_external_id: ids, ended_on: from..).select(:deputy_id)
    scope = Expense.joins(:expense_month)
                   .joins(join_memberships("expense_months.deputy_id", SPENT_ON, kind: "JOIN"))
                   .where(party_memberships: { party_external_id: ids }, expense_months: { deputy_id: members })
    months_from(scope, from)
  end

  # Bills (projects) a deputy authored or co-authored while in this party.
  def party_bills(party)
    authored = PropositionAuthorship
               .joins(:proposition)
               .joins(join_memberships("proposition_authorships.deputy_id", "propositions.presented_on", kind: "JOIN"))
               .where(party_memberships: { party_external_id: party.all_external_ids })
    Proposition.projects.where(id: authored.select(:proposition_id))
  end

  def join_memberships(deputy_column, date_column, kind: "LEFT JOIN")
    "#{kind} party_memberships ON party_memberships.deputy_id = #{deputy_column} " \
    "AND #{date_column} BETWEEN party_memberships.started_on AND party_memberships.ended_on " \
    "LEFT JOIN parties ON parties.external_id = party_memberships.party_external_id"
  end
  private_class_method :join_memberships
end
