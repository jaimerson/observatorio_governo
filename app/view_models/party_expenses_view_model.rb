# A party's quota spending in the current legislature, by month, kind of expense and deputy: the same lines as the
# total on the party's page (PartyAttribution), so deputies count only for their time in the party.
class PartyExpensesViewModel
  CACHE_FOR = 1.hour

  attr_reader :party

  def initialize(party)
    @party = party
  end

  def from = @from ||= Legislature.where(starts_on: ..Date.current).maximum(:starts_on)

  def empty? = breakdown[:kinds].empty?

  def total_cents = breakdown[:kinds].values.sum

  # [[Date (the month's first day), cents], ...], newest first.
  def months = breakdown[:months].sort.reverse.map { |(year, month), cents| [ Date.new(year, month), cents ] }

  # [[kind, cents], ...], biggest first.
  def kinds = breakdown[:kinds].sort_by { |kind, cents| [ -cents, kind.to_s ] }

  # [[Deputy, cents], ...], biggest first.
  def deputies
    @deputies ||= begin
      found = Deputy.where(id: breakdown[:deputies].keys).includes(:state).index_by(&:id)
      breakdown[:deputies].sort_by { |id, cents| [ -cents, id ] }.map { |id, cents| [ found.fetch(id), cents ] }
    end
  end

  private

  def breakdown
    @breakdown ||= if from
      Rails.cache.fetch("party_spending_breakdown/#{party.id}/#{from}", expires_in: CACHE_FOR) do
        PartyAttribution.party_spending_breakdown(party, from: from)
      end
    else
      { kinds: {}, months: {}, deputies: {} }
    end
  end
end
