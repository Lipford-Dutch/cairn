# A short name for a device from its browser's user agent, for the list of
# devices on the settings page: "Safari on iPhone", "Chrome on Android".
module PushSubscription::DeviceName
  BROWSERS = [ [ /Edg\//, "Edge" ], [ /Firefox\//, "Firefox" ], [ /Chrome\//, "Chrome" ], [ /Safari\//, "Safari" ] ].freeze
  SYSTEMS = [ [ /iPhone/, "iPhone" ], [ /iPad/, "iPad" ], [ /Android/, "Android" ], [ /Mac OS X|Macintosh/, "Mac" ],
    [ /Windows/, "Windows" ], [ /CrOS/, "ChromeOS" ], [ /Linux/, "Linux" ] ].freeze

  def self.from(user_agent)
    agent = user_agent.to_s
    browser = BROWSERS.find { |pattern, _| agent.match?(pattern) }&.last || "A browser"
    system = SYSTEMS.find { |pattern, _| agent.match?(pattern) }&.last
    [ browser, system ].compact.join(" on ")
  end
end
