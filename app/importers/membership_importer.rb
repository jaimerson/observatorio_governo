# Turns GET /deputados?idLegislatura=N into LegislatureMemberships. The list holds every deputy of that
# legislature; for the ones we don't have the membership is remembered until they are fetched (UnknownDeputy).
class MembershipImporter
  # Whether being listed as a member is reason enough to fetch a deputy we don't have (voters and authors always
  # are). How far back to go is still to be decided.
  def self.fetch_unknown?(_legislature) = false

  # One page. Idempotent. A deputy whose membership is new may have months of spending we did not
  # know about, so his history is reopened. Returns the number of our deputies on the page.
  def self.page(legislature, body)
    ids = body.fetch("dados").pluck("id")
    known = Deputy.where(external_id: ids).pluck(:external_id, :id).to_h
    UnknownDeputy.note(ids - known.keys, legislature_id: legislature.id, fetch: fetch_unknown?(legislature))
    deputies = known.values
    return 0 if deputies.empty?

    rows = deputies.map { |id| { deputy_id: id, legislature_id: legislature.id } }
    inserted = LegislatureMembership.insert_all(rows, unique_by: %i[deputy_id legislature_id], returning: %w[deputy_id])
    Deputy.where(id: inserted.rows.flatten).update_all(backfill_completed_at: nil) if legislature.ends_on >= ExpensePlan::EARLIEST_DATE
    deputies.size
  end

  # The last page arrived: the legislature's members are all in.
  def self.finish(legislature) = legislature.update_columns(members_fetched_at: Time.current)
end
