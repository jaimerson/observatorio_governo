# A deputy (by the API's id) who was in a party at some point of a legislature.
class PartyLegislatureMember < ApplicationRecord
  belongs_to :party

  # { legislature number => how many people }, oldest first. The same person under two of the party's ids counts once.
  def self.bench_sizes(party) = where(party: party).group(:legislature_number).order(:legislature_number).count
end
