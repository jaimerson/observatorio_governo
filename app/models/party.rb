# A political party, as published by the Câmara dos Deputados open-data API
# (GET /partidos). Rows are written by PartyImporter from background jobs, never during a request.
class Party < ApplicationRecord
  # From when we ask for the parties of the past: the Chamber's first legislature.
  EARLIEST_DATE = Date.new(1826, 1, 1)

  has_many :deputies, dependent: :nullify
  # The party's current leader in the Câmara, set by FetchPartyDetailJob.
  belongs_to :leader, class_name: "Deputy", optional: true

  validates :external_id, presence: true, uniqueness: true
  validates :identifier, :name, presence: true

  # On the Câmara's current list. The others may still exist as parties: they have no deputies now.
  scope :seated, -> { where(seated: true) }
  # What a list of parties to choose from offers: the seated ones, and any a deputy of ours belongs to.
  scope :with_members, -> { seated.or(where(id: Deputy.where.not(party_id: nil).select(:party_id))) }

  # Ids the same party had before being renamed (config/party_former_ids.yml).
  def self.former_ids
    @former_ids ||= YAML.safe_load_file(Rails.root.join("config/party_former_ids.yml"))
                        .to_h { |id, entry| [ id, entry.fetch("former") ] }
  end

  # Those with a page worth listing: the seated ones, and those of the past we have deputies or history for. An
  # earlier name of a renamed party is not one: its page is the current name's.
  def self.listed
    with_history = where(external_id: PartyMembership.select(:party_external_id))
    with_bench = where(id: PartyLegislatureMember.select(:party_id))
    with_members.or(with_history).or(with_bench).merge(under_current_names)
  end

  # Without the records of earlier names of renamed parties: theirs is asked for and shown under the current one.
  def self.under_current_names = where.not(external_id: former_ids.values.flatten)

  # The party this one was renamed to, if it is an earlier name.
  def successor
    current_id, _ = self.class.former_ids.find { |_, former| former.include?(external_id) }
    Party.find_by(external_id: current_id) if current_id
  end

  def former_external_ids = self.class.former_ids.fetch(external_id, [])

  # Every id this party's history may carry.
  def all_external_ids = [ external_id, *former_external_ids ]

  def to_param = "#{id}-#{identifier.parameterize}"
end
