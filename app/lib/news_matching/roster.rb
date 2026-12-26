module NewsMatching
  # Who can be matched: the deputies of the current legislature and the parties, with the ways their names are
  # written. Built once per classification from our own database.
  class Roster
    Person = Data.define(:id, :names, :party_id, :state_abbreviation, :state_name)
    Group = Data.define(:id, :forms, :name, :ambiguous)

    ALIASES = Rails.root.join("config/news_aliases.yml")

    def self.load(aliases: YAML.safe_load_file(ALIASES))
      new(deputies: current_deputies, parties: Party.all.to_a, aliases: aliases)
    end

    def self.current_deputies
      current = Legislature.current
      scope = Deputy.includes(:state)
      scope = scope.where(legislature_id: current.id) if current
      scope.select(:id, :external_id, :name, :electoral_name, :civil_name, :party_id, :state_id).to_a
    end

    attr_reader :people, :groups

    def initialize(deputies:, parties:, aliases: {})
      @people = deputies.map { |deputy| person(deputy, Array(aliases.dig("deputies", deputy.external_id))) }
      @groups = parties.map { |party| group(party, aliases.dig("parties", party.identifier) || {}) }
      @by_name = people.flat_map { |person| person.names.map { |name| [ name, person ] } }
                       .group_by(&:first).transform_values { |pairs| pairs.map(&:last).uniq }
    end

    def empty? = people.empty?

    # { ["maria", "silva"] => [the deputies called that] }
    def by_name = @by_name

    def group_of(party_id) = (@groups_by_id ||= groups.index_by(&:id))[party_id]

    private

    def person(deputy, aliases)
      names = [ deputy.name, deputy.electoral_name, deputy.civil_name, *aliases ]
              .map { |name| Text.new(name.to_s).norms }.reject { |words| words.join.length < 4 }.uniq
      Person.new(id: deputy.id, names: names, party_id: deputy.party_id,
                 state_abbreviation: deputy.state&.abbreviation,
                 state_name: deputy.state && Text.new(deputy.state.name).norms)
    end

    def group(party, config)
      forms = [ party.identifier, *config["forms"] ].uniq
      Group.new(id: party.id, forms: forms, name: Text.new(party.name).norms, ambiguous: config["ambiguous"] == true)
    end
  end
end
