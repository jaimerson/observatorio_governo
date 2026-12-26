# Statistics for one deputy at a time, as a chain: each job makes one API call and then asks
# for the next step, which is worked out from what the database already holds, so a run can stop
# and resume anywhere and is cheap when little changed. A step that fails for good doesn't
# stall it. There are two windows, split at the start of the current month:
#
#   :current  the shallow pass over every active deputy (.pass), one after the other, one job
#             in flight at a time (started by the daily chain, see FetchCurrentStatsJob): office periods, the list
#             of authored bills, the status of the bills presented this month, this month's spending.
#             Someone who just stopped being active is in it once more, for a final refresh (see #final_step).
#   :history  everything older, a BATCH at a time per deputy (FetchDeputyBackfillJob, queued by
#             ScheduleStatsBackfillJob): the newest BATCH_MONTHS months not fetched yet, and the
#             status of the bills presented in them. When nothing older is left the deputy is
#             marked as done (`backfill_completed_at`) and is not queued again.
module StatsChain
  Step = Data.define(:kind, :arguments)

  # Where a chain is working: the window and, for :history, the oldest month this batch covers.
  # `floor` is a Date, :none (everything that is left) or :auto (worked out once the deputy's
  # office periods are known). Travels through the jobs as a string ("history:2024-03-01").
  Scope = Data.define(:window, :floor) do
    def self.parse(value)
      window, floor = value.to_s.split(":", 2)
      return new(:current, nil) unless window == "history"

      new(:history, floor.presence_in(%w[auto none])&.to_sym || (Date.iso8601(floor) if floor) || :auto)
    rescue Date::Error
      new(:history, :auto)
    end

    def to_s = window == :history ? "history:#{floor}" : window.to_s
  end

  JOBS = {
    history: "FetchDeputyHistoryJob",
    propositions: "FetchDeputyPropositionsJob",
    status: "FetchPropositionStatusJob",
    expenses: "FetchExpensesJob"
  }.freeze

  # How many months of spending (and the bills presented in them) one history batch covers.
  BATCH_MONTHS = ENV.fetch("STATS_BATCH_MONTHS", 3).to_i

  # A former deputy's history is collected once: after this many batches in a row broke off, it is left as it is.
  MAX_BACKFILL_FAILURES = 5

  module_function

  # Begins the pass over everyone at the first deputy.
  def start(today: Date.current)
    run(pass.order(:id).first, scope: Scope.new(:current, nil), today: today)
  end

  # A job finished a step for this deputy: queue the next one. In the current window, moves on to
  # the next deputy when this one is done; in the history window, the chain ends with the batch.
  def advance(deputy, scope: Scope.new(:current, nil), today: Date.current) = run(deputy, scope: scope, today: today)

  # A step failed for good (retries used up): give up on this deputy and carry on.
  def skip(deputy, scope: Scope.new(:current, nil), today: Date.current)
    return run(following(deputy), scope: scope, today: today) if scope.window == :current

    deputy.increment!(:backfill_failures)
    return finish(deputy, scope.window, today: today) if deputy.active?
    return finish(deputy, scope.window, today: today) if deputy.backfill_failures < MAX_BACKFILL_FAILURES

    IssueReporter.warn("former deputy backfill left incomplete deputy=#{deputy.external_id}",
                       fingerprint: "former-backfill-gave-up")
    deputy.update_columns(backfill_completed_at: Time.current)
    nil
  end

  # What to fetch next for this deputy in this scope, or nil when it is complete. A :history
  # scope with floor :auto is resolved first (see #resolve).
  def next_step(deputy, scope: Scope.new(:current, nil), today: Date.current)
    return final_step(deputy, today: today) if scope.window == :current && deputy.final_refresh_due?

    scope = resolve(deputy, scope, today: today)
    window, floor = scope.window, scope.floor

    if stale?(deputy.history_fetched_at, window)
      Step.new(:history, [ deputy.external_id ])
    elsif stale?(deputy.propositions_fetched_at, window)
      Step.new(:propositions, [ deputy.external_id ])
    elsif (bill = bills_of(deputy, window, floor, today).status_stale.order(presented_on: :desc, id: :desc).first)
      Step.new(:status, [ bill.external_id ])
    elsif (item = ExpensePlan.next_for(deputy, window: window, floor: floor.is_a?(Date) ? floor : nil, today: today))
      Step.new(:expenses, [ deputy.external_id, item.year, item.month ])
    end
  end

  # The last refresh of someone who left: everything read again since they did. Spending covers their last month
  # in office and the one before, which may have been fetched before it was over.
  def final_step(deputy, today: Date.current)
    if before_leaving?(deputy, deputy.history_fetched_at)
      Step.new(:history, [ deputy.external_id ])
    elsif before_leaving?(deputy, deputy.propositions_fetched_at)
      Step.new(:propositions, [ deputy.external_id ])
    elsif (bill = deputy.propositions.projects.where(presented_on: final_months(deputy, today: today).last..)
                        .status_stale.order(presented_on: :desc, id: :desc).first)
      Step.new(:status, [ bill.external_id ])
    elsif (month = final_months(deputy, today: today).find { |date| month_due?(deputy, date) })
      Step.new(:expenses, [ deputy.external_id, month.year, month.month ])
    end
  end

  # First days of the last month in office and of the one before, newest first.
  def final_months(deputy, today: Date.current)
    ended = deputy.office_periods.maximum(:ended_on) || deputy.left_at.to_date
    last = [ ended, today ].min.beginning_of_month
    [ last, last.prev_month ]
  end

  def month_due?(deputy, date)
    month = deputy.expense_months.find_by(year: date.year, month: date.month)
    return true unless month
    return false if month.failed_at && month.failed_at > ExpensePlan::RETRY_FAILED_AFTER.ago

    before_leaving?(deputy, month.fetched_at)
  end

  # Marks the final refresh as done, unless a month of it failed (the next daily pass tries again).
  def complete_final_refresh(deputy, today: Date.current)
    return unless deputy.final_refresh_due? && final_step(deputy, today: today).nil?

    failed = final_months(deputy, today: today).any? do |date|
      deputy.expense_months.where(year: date.year, month: date.month).where.not(failed_at: nil).exists?
    end
    deputy.update_columns(final_refreshed_at: Time.current) unless failed
  end

  def before_leaving?(deputy, fetched_at) = fetched_at.nil? || fetched_at < deputy.left_at

  # Turns floor :auto into a date (or :none) once the office periods and bill list exist, so that
  # the batch is chosen from what is really left to fetch. Until then it stays :auto.
  def resolve(deputy, scope, today: Date.current)
    return scope unless scope.window == :history && scope.floor == :auto
    return scope unless deputy.history_fetched_at && deputy.propositions_fetched_at

    Scope.new(:history, batch_floor(deputy, today: today) || :none)
  end

  # The first day of the oldest month of the next batch: the BATCH_MONTHS-th newest month of
  # spending still to fetch. nil when that many are not left, i.e. the next batch is everything.
  def batch_floor(deputy, months: BATCH_MONTHS, today: Date.current)
    pending = ExpensePlan.pending_months(deputy, window: :history, today: today)
    return if pending.size <= months

    Date.new(*pending[months - 1], 1)
  end

  # Is there anything older that has not been fetched (or had to be given up on for now)?
  def more_history?(deputy, today: Date.current)
    return true if next_step(deputy, scope: Scope.new(:history, :none), today: today).present?

    failed = deputy.expense_months.where.not(failed_at: nil)
    failed = failed.where(failures: ...ExpenseMonth::GIVE_UP_AFTER) unless deputy.active?
    failed.exists?
  end

  def run(deputy, scope:, today:)
    while deputy
      step = next_step(deputy, scope: scope, today: today)
      return enqueue(step, deputy, resolve(deputy, scope, today: today)) if step
      if scope.window == :history
        deputy.update_columns(backfill_failures: 0) # this batch ran to its end
        return finish(deputy, scope.window, today: today)
      end

      complete_final_refresh(deputy, today: today)
      deputy = following(deputy)
    end
  end

  def enqueue(step, deputy, scope)
    JOBS.fetch(step.kind).constantize.perform_later(*step.arguments, chain_deputy: deputy.external_id,
                                                                     chain_window: scope.to_s)
    step
  end

  # A history batch is done for this deputy. If nothing older is left, remember it, so the
  # deputy is not queued again; otherwise the next batch comes with the next scheduled run.
  def finish(deputy, window, today: Date.current)
    deputy.update_columns(backfill_completed_at: Time.current) if window == :history && !more_history?(deputy,
                                                                                                       today: today)
    nil
  end

  def following(deputy) = pass.where("id > ?", deputy.id).order(:id).first

  # Who the current pass covers: active deputies, and whoever stopped being one and is owed a final refresh.
  def pass = Deputy.active.or(Deputy.owed_final_refresh)

  # The current window refreshes the office periods and bill list weekly; the history window
  # only needs them to exist (the current pass keeps them fresh).
  def stale?(fetched_at, window) = fetched_at.nil? || (window == :current && fetched_at < Deputy::REFRESH_AFTER.ago)

  # The bills whose status is wanted: those presented this month (current), or the older ones from
  # the batch's floor on (history). Bills with no date are only taken when the batch is "everything".
  def bills_of(deputy, window, floor, today)
    this_month = today.beginning_of_month
    bills = deputy.propositions.projects
    return bills.where(presented_on: this_month..) if window == :current

    older = bills.where(presented_on: ...this_month)
    return older.or(bills.where(presented_on: nil)) unless floor.is_a?(Date)

    older.where(presented_on: floor..)
  end
end
