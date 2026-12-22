# Turns GET /deputados?idLegislatura=N into LegislatureMemberships, for the deputies we have
# (the list holds every deputy of that legislature, most of them long gone and not ours).
class MembershipImporter
  # One page. Idempotent. A deputy whose membership is new may have months of spending we did not
  # know about, so his history is reopened. Returns the number of our deputies on the page.
  def self.page(legislature, body)
    ids = body.fetch("dados").pluck("id")
    deputies = Deputy.where(external_id: ids).pluck(:id)
    return 0 if deputies.empty?

    rows = deputies.map { |id| { deputy_id: id, legislature_id: legislature.id } }
    inserted = LegislatureMembership.insert_all(rows, unique_by: %i[deputy_id legislature_id], returning: %w[deputy_id])
    Deputy.where(id: inserted.rows.flatten).update_all(backfill_completed_at: nil) if legislature.ends_on >= ExpensePlan::EARLIEST_DATE
    deputies.size
  end

  # The last page arrived: the legislature's members are all in.
  def self.finish(legislature) = legislature.update_columns(members_fetched_at: Time.current)
end
