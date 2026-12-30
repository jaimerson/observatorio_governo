# A short name for a signed-in device ("Firefox · Linux"), from its User-Agent. Only the name is stored.
module DeviceName
  # Order matters: most browsers also claim to be Chrome or Safari, and phones to be Linux or Mac.
  BROWSERS = {
    "Edge" => %r{Edg(e|A|iOS)?/}, "Opera" => %r{OPR/|Opera}, "Samsung Internet" => %r{SamsungBrowser/},
    "Firefox" => %r{Firefox/|FxiOS/}, "Chrome" => %r{Chrome/|CriOS/}, "Safari" => %r{Safari/}
  }.freeze
  SYSTEMS = {
    "iPhone" => /iPhone/, "iPad" => /iPad/, "Android" => /Android/, "Windows" => /Windows/, "ChromeOS" => /CrOS/,
    "macOS" => /Mac OS X/, "Linux" => /Linux/
  }.freeze

  module_function

  def from(user_agent)
    [ BROWSERS, SYSTEMS ].filter_map { |names| names.find { |_, pattern| pattern.match?(user_agent.to_s) }&.first }
                         .join(" · ").presence
  end
end
