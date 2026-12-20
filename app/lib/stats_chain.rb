# The "shallow" statistics pass: for every deputy, in turn, everything about the current
# legislature (and the deputy's whole office history and list of bills, which are one call each):
#   1. when they were in office,          3. the status of each bill of this legislature,
#   2. the bills they authored,            4. their spending, month by month.
# It is a chain, like the daily refresh: each job makes one API call and then asks for the
# next step, which is worked out from what the database already holds, so a run can stop and
# resume anywhere and is cheap when little changed. Deputy after deputy, one job in flight
# at a time, which stays well inside the throttle. The long history before this legislature
# is ScheduleStatsBackfillJob's business, not the chain's.
module StatsChain
  Step = Data.define(:kind, :arguments)

  JOBS = {
    history: "FetchDeputyHistoryJob",
    propositions: "FetchDeputyPropositionsJob",
    status: "FetchPropositionStatusJob",
    expenses: "FetchExpensesJob"
  }.freeze

  module_function

  # Begins the pass at the first deputy.
  def start(today: Date.current) = run(Deputy.order(:id).first, today: today)

  # A job finished a step for this deputy: queue the next one, moving on to the next deputy when done.
  def advance(deputy, today: Date.current) = run(deputy, today: today)

  # A step failed for good (retries used up): give up on this deputy and carry on with the next.
  def skip(deputy, today: Date.current) = run(following(deputy), today: today)

  # What to fetch next for this deputy, or nil when the current legislature is complete.
  def next_step(deputy, today: Date.current)
    legislature = Legislature.current(today)

    if deputy.history_fetched_at.nil? || deputy.history_fetched_at < Deputy::REFRESH_AFTER.ago
      Step.new(:history, [ deputy.external_id ])
    elsif deputy.propositions_fetched_at.nil? || deputy.propositions_fetched_at < Deputy::REFRESH_AFTER.ago
      Step.new(:propositions, [ deputy.external_id ])
    elsif (bill = bills_of(deputy, legislature).status_stale.order(presented_on: :desc, id: :desc).first)
      Step.new(:status, [ bill.external_id ])
    elsif (item = ExpensePlan.next_for(deputy, window: :current, today: today))
      Step.new(:expenses, [ deputy.external_id, item.year, item.month ])
    end
  end

  def run(deputy, today:)
    while deputy
      step = next_step(deputy, today: today)
      return enqueue(step, deputy) if step

      deputy = following(deputy)
    end
  end

  def enqueue(step, deputy)
    JOBS.fetch(step.kind).constantize.perform_later(*step.arguments, chain_deputy: deputy.external_id)
    step
  end

  def following(deputy) = Deputy.where("id > ?", deputy.id).order(:id).first

  def bills_of(deputy, legislature)
    bills = deputy.propositions.projects
    legislature ? bills.presented_between(legislature.period) : bills
  end
end
