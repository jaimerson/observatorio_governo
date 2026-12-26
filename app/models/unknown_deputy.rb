# A deputy the API mentions (a voter, an author, a member of a legislature) that we have no row for. Holds only ids:
# what to link to the deputy once fetched (FetchUnknownDeputyJob), and whether a fetch is under way, so that an id
# showing up in hundreds of votings is asked for once.
class UnknownDeputy < ApplicationRecord
  RETRY_LOST_AFTER = 1.day # asked for and never heard of again: the job was lost
  RETRY_FAILED_AFTER = 7.days
  SPACING = 0.2 # seconds between the fetches queued together

  class << self
    # Records ids we don't have, with what mentioned them, and (with `fetch`) queues the ones not already asked for.
    def note(external_ids, legislature_id: nil, proposition_id: nil, fetch: true)
      ids = external_ids.compact.uniq.sort
      return if ids.empty?

      insert_all(ids.map { |id| { external_id: id } }, unique_by: :external_id)
      remember_legislature(ids, legislature_id) if legislature_id
      remember_proposition(ids, proposition_id) if proposition_id
      Deputy.where(external_id: ids).find_each { |deputy| resolve(deputy) } # created while we were reading
      queue(claim(ids)) if fetch
    end

    # The deputy exists now: link what was waiting for them.
    def resolve(deputy)
      record = find_by(external_id: deputy.external_id) or return

      memberships = record.legislature_ids.map { |id| { deputy_id: deputy.id, legislature_id: id } }
      LegislatureMembership.insert_all(memberships, unique_by: %i[deputy_id legislature_id]) if memberships.any?
      authorships = record.proposition_ids.map { |id| { deputy_id: deputy.id, proposition_id: id } }
      PropositionAuthorship.insert_all(authorships, unique_by: %i[deputy_id proposition_id]) if authorships.any?
      record.update!(resolved_at: Time.current, failed_at: nil, legislature_ids: [], proposition_ids: [])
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

    def claim(ids)
      due = where(external_id: ids, resolved_at: nil)
            .where("requested_at IS NULL OR requested_at < ?", RETRY_LOST_AFTER.ago)
            .where("failed_at IS NULL OR failed_at < ?", RETRY_FAILED_AFTER.ago)
      transaction do
        claimed = due.order(:external_id).lock.pluck(:external_id)
        where(external_id: claimed).update_all(requested_at: Time.current, failed_at: nil)
        claimed
      end
    end

    def queue(ids)
      ids.each_with_index { |id, i| FetchUnknownDeputyJob.set(wait: (i * SPACING).seconds).perform_later(id) }
    end
  end
end
