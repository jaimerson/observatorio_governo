# Every party, the one with most deputies in office first.
class PartiesIndex
  Entry = Data.define(:party, :deputies_count)

  def entries
    @entries ||= begin
      counts = Deputy.where(situation: PartyViewModel::IN_OFFICE).group(:party_id).count
      Party.order(:identifier).map { |party| Entry.new(party, counts.fetch(party.id, 0)) }
           .sort_by { |entry| [ -entry.deputies_count, entry.party.identifier ] }
    end
  end
end
