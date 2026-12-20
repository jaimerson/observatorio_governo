# Statistics for one deputy at a time, as a chain: each job makes one API call and then asks
# for the next step, which is worked out from what the database already holds, so a run can stop
# and resume anywhere and is cheap when little changed. A step that fails for good doesn't
# stall it. There are two windows, split at the start of the current legislature:
#
#   :current  the shallow pass over EVERY deputy, deputy after deputy, one job in flight at a
#             time (started by the daily chain, see FetchCurrentStatsJob): office periods, the
#             list of authored bills, the status of this legislature's bills, its spending.
#   :history  the long past of ONE deputy (FetchDeputyBackfillJob, queued a deputy at a time by
#             ScheduleStatsBackfillJob): the status of older bills and spending back to 2009.
module StatsChain
  Step = Data.define(:kind, :arguments)

  JOBS = {
    history: "FetchDeputyHistoryJob",
    propositions: "FetchDeputyPropositionsJob",
    status: "FetchPropositionStatusJob",
    expenses: "FetchExpensesJob"
  }.freeze

  module_function

  # Begins the pass over everyone at the first deputy.
  def start(today: Date.current) = run(Deputy.order(:id).first, window: :current, today: today)

  # A job finished a step for this deputy: queue the next one. In the current window, moves on to
  # the next deputy when this one is done; in the history window, the chain ends with the deputy.
  def advance(deputy, window: :current, today: Date.current) = run(deputy, window: window, today: today)

  # A step failed for good (retries used up): give up on this deputy and carry on.
  def skip(deputy, window: :current, today: Date.current)
    window == :current ? run(following(deputy), window: window, today: today) : finish(deputy, window)
  end

  # What to fetch next for this deputy in this window, or nil when it is complete.
  def next_step(deputy, window: :current, today: Date.current)
    legislature = Legislature.current(today)

    if stale?(deputy.history_fetched_at, window)
      Step.new(:history, [ deputy.external_id ])
    elsif stale?(deputy.propositions_fetched_at, window)
      Step.new(:propositions, [ deputy.external_id ])
    elsif (bill = bills_of(deputy, legislature, window).status_stale.order(presented_on: :desc, id: :desc).first)
      Step.new(:status, [ bill.external_id ])
    elsif (item = ExpensePlan.next_for(deputy, window: window, today: today))
      Step.new(:expenses, [ deputy.external_id, item.year, item.month ])
    end
  end

  def run(deputy, window:, today:)
    while deputy
      step = next_step(deputy, window: window, today: today)
      return enqueue(step, deputy, window) if step
      return finish(deputy, window) if window == :history

      deputy = following(deputy)
    end
  end

  def enqueue(step, deputy, window)
    JOBS.fetch(step.kind).constantize.perform_later(*step.arguments, chain_deputy: deputy.external_id, chain_window: window.to_s)
    step
  end

  # The history window is done for this deputy: remember it, so it is not queued again.
  def finish(deputy, window)
    deputy.update_columns(backfill_completed_at: Time.current) if window == :history
    nil
  end

  def following(deputy) = Deputy.where("id > ?", deputy.id).order(:id).first

  # The current window refreshes the office periods and bill list weekly; the history window
  # only needs them to exist (the current pass keeps them fresh).
  def stale?(fetched_at, window) = fetched_at.nil? || (window == :current && fetched_at < Deputy::REFRESH_AFTER.ago)

  def bills_of(deputy, legislature, window)
    bills = deputy.propositions.projects
    return bills unless legislature

    if window == :current
      bills.presented_between(legislature.period)
    else
      bills.where("presented_on < ? OR presented_on IS NULL", legislature.starts_on)
    end
  end
end
