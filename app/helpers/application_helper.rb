module ApplicationHelper
  # First and last name's first letters, for the account menu's circle.
  def initials(name)
    words = name.split
    [ words.first, (words.last if words.size > 1) ].compact.map { |word| word[0].upcase }.join
  end
end
