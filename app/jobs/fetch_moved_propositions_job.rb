# GET /proposicoes by period of movement: the bills whose status may have changed since the last run that finished.
# The ones we hold (whoever their authors are) get their status fetched again, one call each. One page per job; a long
# gap is walked in windows, and the day reached is only recorded when a window's last page is in.
class FetchMovedPropositionsJob < ApplicationJob
  include CamaraApi

  queue_as :default

  MARK = "moved_propositions".freeze
  OVERLAP = 2 # days read again, for movements registered late
  FIRST_REACH = 7 # days, on the very first run
  WINDOW = 30 # days: the API refuses very long periods
  SPACING = 0.2 # seconds between the status jobs of a page
  RETRY_AFTER = 1.day

  after_discard do |job, error|
    IssueReporter.warn("moved bills not read (#{error.class}); the next run reads them again",
                       fingerprint: "moved-propositions-gave-up")
  end

  def self.window(today: Date.current)
    reached = SyncMark.reached(MARK)
    from = reached ? reached - OVERLAP : today - FIRST_REACH
    [ from, [ from + WINDOW, today ].min ]
  end

  def perform(from = nil, to = nil, page = 1)
    from, to = self.class.window.map(&:iso8601) unless from
    body = camara.moved_propositions(from: Date.iso8601(from), to: Date.iso8601(to), page: page)
    queue_statuses(PropositionImporter.moved(body, retry_after: RETRY_AFTER))

    return self.class.perform_later(from, to, page + 1) if Camara::Client.next_page?(body)

    SyncMark.reach!(MARK, Date.iso8601(to))
    self.class.perform_later if Date.iso8601(to) < Date.current
  end

  private

  def queue_statuses(ids)
    ids.each_with_index { |id, i| FetchPropositionStatusJob.set(wait: (i * SPACING).seconds).perform_later(id) }
  end
end
