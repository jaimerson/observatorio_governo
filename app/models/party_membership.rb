# A stretch in which a deputy belonged to a party (see PartyMembershipImporter). Events (votes, bills, spending)
# belong to the party the deputy was in on their date; a date no stretch covers is unknown.
class PartyMembership < ApplicationRecord
  belongs_to :deputy

  validates :party_identifier, :started_on, :ended_on, presence: true

  scope :on, lambda { |date|
    where("party_memberships.started_on <= :date AND party_memberships.ended_on >= :date", date: date)
  }
end
