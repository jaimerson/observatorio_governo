# Which months of votings are still to fetch. Votings are shared by every deputy (the API has one list
# of votings and, for each, everyone's vote), so history is walked month by month, newest first, not per deputy.
# The oldest month worth having is the start of the oldest legislature any deputy in office sat in.
module VotingPlan
  EARLIEST = Date.new(1999, 2, 1) # the API's votings start around here
  COMPLETE_CACHE_FOR = 10.minutes

  module_function

  def floor
    # Deputies in office only: the ones who left must not push the history (and so the deputies to fetch) back.
    started = Legislature.joins(memberships: :deputy).merge(Deputy.in_office).minimum(:starts_on)
    [ started || Date.current.beginning_of_year, EARLIEST ].max.beginning_of_month
  end

  # The months (as [year, month]) the cron keeps fresh: this one and the one before.
  def recent(today = Date.current) = [ today, today.prev_month ].map { |date| [ date.year, date.month ] }

  # Up to `limit` months, newest first, from last month back to the floor, that are not complete and
  # not being worked on or recently failed.
  def next_months(limit, today: Date.current)
    done = VotingMonth.where.not(completed_at: nil).pluck(:year, :month).to_set
    busy = VotingMonth.where("requested_at > ? OR failed_at > ?", VotingMonth::CLAIM_FOR.ago,
                             VotingMonth::RETRY_FAILED_AFTER.ago).pluck(:year, :month).to_set
    oldest = floor
    day = today.beginning_of_month.prev_month
    months = []
    while day >= oldest && months.size < limit
      key = [ day.year, day.month ]
      months << key unless done.include?(key) || busy.include?(key)
      day = day.prev_month
    end
    months
  end

  # Every month from the floor to last month is complete. Asked on every deputy page, so it is one query,
  # remembered for a few minutes.
  def complete?(today: Date.current)
    Rails.cache.fetch("voting_plan/complete/#{today}", expires_in: COMPLETE_CACHE_FOR) do
      oldest = floor
      newest = today.beginning_of_month.prev_month
      expected = (newest.year * 12 + newest.month) - (oldest.year * 12 + oldest.month) + 1
      done = VotingMonth.where.not(completed_at: nil)
                        .where("make_date(year, month, 1) BETWEEN ? AND ?", oldest, newest).count
      done >= expected
    end
  end
end
