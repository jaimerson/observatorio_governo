# The fingerprint of an article that was about no deputy or party: all we keep of it.
class NewsSkippedUrl < ApplicationRecord
  def self.digest(url) = Digest::SHA256.hexdigest(url)
end
