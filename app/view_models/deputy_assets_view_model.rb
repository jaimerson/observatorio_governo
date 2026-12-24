# Everything the declared-assets page and the chart on a deputy's page show: the elections the deputy declared assets
# in (one declaration per year), the lines of the one asked for (the latest by default) and their totals by type.
# Built from the whitelisted request params (ano). Reads only from our database.
class DeputyAssetsViewModel
  TypeTotal = Data.define(:name, :count, :cents)

  attr_reader :deputy

  def initialize(deputy, params = {})
    @deputy = deputy
    @params = params
  end

  # Candidacies whose assets we have, newest election first, one per year.
  def declarations = @declarations ||= deputy.candidacies.declared.newest_first.to_a.uniq(&:election_year)

  def empty? = declarations.empty?

  # "Deputado federal · PSD-SP", from what the TSE gave (a missing party or office leaves no dangling dash or dot).
  def candidacy_line(declaration)
    place = [ declaration.party_identifier, declaration.state_abbreviation ].compact_blank.join("-")
    [ declaration.office.to_s.capitalize, place ].compact_blank.join(" · ")
  end
  def latest = declarations.first

  # The election asked for in the URL (a year we have no declaration for is a 404), or the latest.
  def declaration
    return @declaration if defined?(@declaration)

    @declaration = if params[:ano].present?
      declarations.find { |d| d.election_year == params[:ano].to_i } || raise(ActiveRecord::RecordNotFound)
    else
      latest
    end
  end

  # Every line, the most valuable first.
  def assets = @assets ||= declaration.declared_assets.biggest_first.to_a

  # What the assets add up to, by kind of asset, the biggest first.
  def by_type
    @by_type ||= assets.group_by(&:type_name)
                       .map { |name, lines| TypeTotal.new(name, lines.size, lines.sum(&:value_cents)) }
                       .sort_by { |total| -total.cents }
  end

  # The chart marks the election being looked at; on a deputy's page (no year) it marks none.
  def chart = @chart ||= AssetsChart.new(declarations, selected: (declaration if params[:ano].present?))

  private

  attr_reader :params
end
