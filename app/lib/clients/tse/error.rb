module Tse
  # A download or lookup at the TSE failed (network, bad status, a truncated file): worth retrying later.
  class Error < StandardError; end
end
