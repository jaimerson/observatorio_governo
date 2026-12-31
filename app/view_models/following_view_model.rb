# /seguindo: everything the user follows, by category, each alphabetical by the name shown (ignoring case and accents).
class FollowingViewModel
  Category = Data.define(:kind, :targets)

  attr_reader :user

  def initialize(user)
    @user = user
  end

  # Always the three, in this order, empty or not. One query for everything.
  def categories
    @categories ||= begin
      follows = user.follows.eager_load(:deputy, :party, :state).to_a
      Follow::TARGETS.map do |kind, model|
        targets = follows.filter_map(&model.model_name.singular.to_sym)
        Category.new(kind, targets.sort_by { |target| I18n.transliterate(label(target)).downcase })
      end
    end
  end

  def label(target) = target.is_a?(Party) ? target.identifier : target.name
end
