module ApplicationHelper
  # First and last name's first letters, for the account menu's circle.
  def initials(name)
    words = name.split
    [ words.first, (words.last if words.size > 1) ].compact.map { |word| word[0].upcase }.join
  end

  # A bill's short name: "PL 5/2024".
  def proposition_label(bill)
    [ bill.type_code, [ bill.number, bill.year ].compact.join("/") ].compact_blank.join(" ")
  end
end
