# The same GET /deputados/{id}/historico that gives the office periods also says which party the deputy belonged to at
# each status change. A party holds from its entry until the next one, never past the end of that entry's legislature.
#
# Every past legislature also carries an entry "Partido no início da legislatura" dated at the start of the *current*
# one, so an entry dated outside its own legislature says nothing about when: it is left out. What isn't covered stays
# unknown; it is never guessed from the current party.
class PartyMembershipImporter
  # Changes are recorded a little before the legislature starts (a party switch ahead of taking office).
  EARLY = 31.days

  # Replaces the deputy's stretches. Without legislatures there is nothing to check dates against: left alone.
  def self.history(deputy, body)
    legislatures = Legislature.all.to_h { |legislature| [ legislature.external_id, legislature.period ] }
    return if legislatures.empty?

    rows = stretches(body.fetch("dados"), legislatures).map { |stretch| stretch.merge(deputy_id: deputy.id) }
    PartyMembership.transaction do
      PartyMembership.where(deputy_id: deputy.id).delete_all
      PartyMembership.insert_all!(rows) if rows.any?
    end
  end

  # [{party_identifier:, party_external_id:, started_on:, ended_on:}] in date order, not overlapping.
  def self.stretches(entries, legislatures)
    stretches = entries.group_by { |entry| entry["idLegislatura"] }.flat_map do |id, list|
      period = legislatures[id]
      period ? stretches_of(list, period) : []
    end
    merge(stretches.sort_by { |stretch| stretch[:started_on] })
  end

  def self.stretches_of(entries, period)
    # Entries of the same instant keep the API's order, so the result does not depend on the sort.
    changes = entries.filter_map { |entry| change(entry, period) }
    changes = changes.each_with_index.sort_by { |change, index| [ change.first, index ] }.map(&:first)
    changes.each_with_index.filter_map do |(_, date, identifier, external_id), index|
      following = changes[index + 1]
      started_on = [ date, period.begin ].max
      ended_on = following ? [ following[1], period.begin ].max - 1 : period.end
      next if ended_on < started_on # changed again the same day

      { party_identifier: identifier, party_external_id: external_id, started_on: started_on, ended_on: ended_on }
    end
  end

  def self.change(entry, period)
    identifier = entry["siglaPartido"].to_s.strip.first(20).presence or return
    date = Date.iso8601(entry["dataHora"].to_s[0, 10])
    return unless date.between?(period.begin - EARLY, period.end)

    [ entry["dataHora"].to_s, date, identifier, Camara::Client.id_from_uri(entry["uriPartido"]) ]
  rescue Date::Error
    nil
  end

  def self.merge(stretches)
    stretches.each_with_object([]) do |stretch, merged|
      last = merged.last
      same = last && last.values_at(:party_identifier, :party_external_id) ==
                     stretch.values_at(:party_identifier, :party_external_id)
      if same && last[:ended_on] + 1 >= stretch[:started_on]
        last[:ended_on] = stretch[:ended_on]
      else
        merged << stretch
      end
    end
  end
  private_class_method :stretches_of, :change, :merge
end
