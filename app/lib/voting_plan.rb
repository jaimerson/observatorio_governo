# Which months of votings are still to fetch. Votings are shared by every deputy (the API has one list
# of votings and, for each, everyone's vote), so history is walked month by month, newest first, not per deputy.
# The oldest month worth having is the start of the oldest legislature any of our deputies sat in.
module VotingPlan
  EARLIEST = Date.new(1999, 2, 1) # the API's votings start around here

  module_function

  def floor
    started = Legislature.joins(:memberships).minimum(:starts_on)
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
    months = []
    day = today.beginning_of_month.prev_month
    while day >= floor && months.size < limit
      key = [ day.year, day.month ]
      months << key unless done.include?(key) || busy.include?(key)
      day = day.prev_month
    end
    months
  end

  # No month between the floor and last month is left.
  def complete?(today: Date.current)
    day = today.beginning_of_month.prev_month
    months = []
    while day >= floor
      months << [ day.year, day.month ]
      day = day.prev_month
    end
    (months - VotingMonth.where.not(completed_at: nil).pluck(:year, :month)).empty?
  end
end
