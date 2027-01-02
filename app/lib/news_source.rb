# One outlet of config/news_sources.yml. The file is checked when read: a bad entry fails loudly (a spec reads it).
NewsSource = Data.define(:key, :name, :url, :enabled, :every, :limit, :sections, :categories, :summaries,
                         :image_hosts) do
  def self.all
    @all ||= load(Rails.root.join("config/news_sources.yml"))
  end

  def self.load(path)
    sources = YAML.safe_load_file(path).fetch("sources").map { |entry| build(**entry.symbolize_keys) }
    raise ArgumentError, "duplicate news source key in #{path}" if sources.map(&:key).uniq.size != sources.size

    sources
  end

  def self.build(key:, name:, url:, enabled: true, every: 30, limit: 100, sections: [], categories: [],
                 summaries: true, image_hosts: [])
    raise ArgumentError, "invalid news source key #{key.inspect}" unless key.to_s.match?(/\A[a-z0-9-]+\z/)
    raise ArgumentError, "news source #{key} needs an https URL" unless HttpUrl.sanitize(url)&.start_with?("https://")

    new(key: key, name: name.to_s, url: url, enabled: enabled == true, every: Integer(every), limit: Integer(limit),
        sections: Array(sections).map(&:to_s), categories: Array(categories).map(&:to_s), summaries: summaries == true,
        image_hosts: Array(image_hosts).map(&:to_s))
  end

  def self.enabled = all.select(&:enabled)

  def self.find(key) = all.find { |source| source.key == key }

  def host = URI(url).host

  # Whether this picture may be kept and shown.
  def image?(image_url)
    uri = URI.parse(image_url.to_s)
    uri.is_a?(URI::HTTPS) && image_hosts.include?(uri.host)
  rescue URI::InvalidURIError
    false
  end

  # For a general feed, only the items about politics: by the first segment of their path, or by their categories.
  def covers?(item)
    (sections.empty? || sections.include?(URI(item.url).path.to_s.split("/")[1])) &&
      (categories.empty? || categories.intersect?(item.categories))
  end
end
