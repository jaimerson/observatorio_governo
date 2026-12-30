# Turns GET /deputados/{id}/historico into the stretches in which the deputy was in office.
# The history is a list of status changes ("Exercício", "SUPLENCIA", "FIM_MANDATO",
# "CONVOCADO"...; some entries have no status and are ignored). Only "Exercício" means the
# deputy is serving: any other status ends the stretch. The same entries give the party over time
# (PartyMembershipImporter), so both are stored from this one call.
class OfficePeriodImporter
  IN_OFFICE = "exercicio".freeze

  # Replaces the deputy's periods. Returns them.
  def self.history(deputy, body)
    periods = periods_from(body.fetch("dados"))

    OfficePeriod.transaction do
      Deputy.where(id: deputy.id).lock.pick(:id) # two jobs may read the same history at once
      deputy.office_periods.delete_all
      periods.each { |started_on, ended_on| deputy.office_periods.create!(started_on: started_on, ended_on: ended_on) }
      PartyMembershipImporter.history(deputy, body)
      deputy.close_open_office_periods
      deputy.update_columns(history_fetched_at: Time.current)
    end
    periods
  end

  # [[start, end_or_nil], ...] in date order.
  def self.periods_from(entries)
    changes = entries.filter_map do |entry|
      status = entry["situacao"].presence or next
      date = parse_date(entry["dataHora"]) or next
      [ entry["dataHora"].to_s, date, I18n.transliterate(status).downcase == IN_OFFICE ]
    end

    periods = []
    started = nil
    changes.sort_by(&:first).each do |_, date, serving|
      if serving
        started ||= date
      elsif started
        periods << [ started, [ date, started ].max ]
        started = nil
      end
    end
    periods << [ started, nil ] if started
    periods
  end

  def self.parse_date(value)
    Date.iso8601(value.to_s[0, 10])
  rescue Date::Error
    nil
  end
  private_class_method :parse_date
end
