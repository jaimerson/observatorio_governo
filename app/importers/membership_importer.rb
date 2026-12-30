# Turns GET /deputados?idLegislatura=N into LegislatureMemberships. The list holds every deputy of that
# legislature; the ones we don't have are noted, to be fetched, with their memberships (UnknownDeputy).
class MembershipImporter
  # One page. Idempotent. A deputy whose membership is new may have months of spending we did not
  # know about, so his history is reopened. Returns the number of our deputies on the page.
  def self.page(legislature, body)
    ids = body.fetch("dados").pluck("id")
    known = Deputy.where(external_id: ids).pluck(:external_id, :id).to_h
    UnknownDeputy.note(ids - known.keys, legislature_id: legislature.id)
    deputies = known.values
    return 0 if deputies.empty?

    rows = deputies.map { |id| { deputy_id: id, legislature_id: legislature.id } }
    inserted = LegislatureMembership.insert_all(rows, unique_by: %i[deputy_id legislature_id], returning: %w[deputy_id])
    if legislature.ends_on >= ExpensePlan::EARLIEST_DATE
      Deputy.where(id: inserted.rows.flatten).update_all(backfill_completed_at: nil)
    end
    deputies.size
  end

  # The last page arrived: the legislature's members are all in.
  def self.finish(legislature) = legislature.update_columns(members_fetched_at: Time.current)
end
