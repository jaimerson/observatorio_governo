# A deputy the API mentions (a voter, an author, a member of a legislature) that we have no row for. Holds only ids:
# what to link to the deputy once fetched (FetchUnknownDeputyJob), and whether a fetch is under way, so that an id
# showing up in hundreds of votings is asked for once.
class UnknownDeputy < ApplicationRecord
  RETRY_LOST_AFTER = 1.day # asked for and never heard of again: the job was lost
  RETRY_FAILED_AFTER = 7.days
  MAX_FAILURES = 3

  # Still worth asking for, and not being asked for now.
  scope :due, lambda {
    where(resolved_at: nil, failures: ...MAX_FAILURES)
      .where("requested_at IS NULL OR requested_at < ?", RETRY_LOST_AFTER.ago)
      .where("failed_at IS NULL OR failed_at < ?", RETRY_FAILED_AFTER.ago)
  }

  class << self
    # Records ids we don't have, with what mentioned them. ScheduleCatchUpJob fetches them, a batch at a time.
    def note(external_ids, legislature_id: nil, proposition_id: nil)
      ids = external_ids.compact.uniq.sort
      return if ids.empty?

      insert_all(ids.map { |id| { external_id: id } }, unique_by: :external_id)
      remember_legislature(ids, legislature_id) if legislature_id
      remember_proposition(ids, proposition_id) if proposition_id
      Deputy.where(external_id: ids).find_each { |deputy| resolve(deputy) } # created while we were reading
    end

    # Takes up to `limit` ids to fetch now, the never asked for first, the highest (most recent) ids first.
    def claim(limit)
      transaction do
        ids = due.order(Arel.sql("requested_at ASC NULLS FIRST, external_id DESC")).limit(limit)
                 .lock("FOR UPDATE SKIP LOCKED").pluck(:external_id)
        where(external_id: ids).update_all(requested_at: Time.current, failed_at: nil)
        ids
      end
    end

    # The deputy exists now: link what was waiting for them.
    def resolve(deputy)
      record = find_by(external_id: deputy.external_id) or return

      # Locked, so that nothing noted while we link is emptied unread.
      record.with_lock do
        memberships = record.legislature_ids.map { |id| { deputy_id: deputy.id, legislature_id: id } }
        LegislatureMembership.insert_all(memberships, unique_by: %i[deputy_id legislature_id]) if memberships.any?
        authorships = record.proposition_ids.map { |id| { deputy_id: deputy.id, proposition_id: id } }
        PropositionAuthorship.insert_all(authorships, unique_by: %i[deputy_id proposition_id]) if authorships.any?
        record.update!(resolved_at: Time.current, failed_at: nil, legislature_ids: [], proposition_ids: [])
      end
    end

    private

    def remember_legislature(ids, value)
      where(external_id: ids).where.not("? = ANY(legislature_ids)", value)
                             .update_all([ "legislature_ids = array_append(legislature_ids, ?)", value ])
    end

    def remember_proposition(ids, value)
      where(external_id: ids).where.not("? = ANY(proposition_ids)", value)
                             .update_all([ "proposition_ids = array_append(proposition_ids, ?)", value ])
    end
  end
end
