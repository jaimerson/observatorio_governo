# Third-party URLs (photos, websites, social profiles) end up in links and SVG
# <image href>, so only plain http(s) URLs are ever kept: `javascript:`, `data:` and
# friends must never be stored or rendered.
module HttpUrl
  # The stripped URL if it is http(s) with a host, else nil.
  def self.sanitize(value)
    uri = URI.parse(value.to_s.strip)
    value.to_s.strip if uri.is_a?(URI::HTTP) && uri.host.present?
  rescue URI::InvalidURIError
    nil
  end
end
