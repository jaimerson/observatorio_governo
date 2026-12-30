# The parties with a seat, the one with most deputies in office first; then those of the past (Party.listed).
class PartiesIndex
  Entry = Data.define(:party, :deputies_count)

  def entries
    @entries ||= begin
      counts = Deputy.in_office.group(:party_id).count
      Party.seated.order(:identifier).map { |party| Entry.new(party, counts.fetch(party.id, 0)) }
           .sort_by { |entry| [ -entry.deputies_count, entry.party.identifier ] }
    end
  end

  def past = @past ||= Party.listed.where(seated: false).order(:identifier).to_a
end
