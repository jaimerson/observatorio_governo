module Claude
  # This request got no usable text (refused, cut off, malformed, or not accepted): retrying it would not help.
  class Rejected < StandardError; end
end
