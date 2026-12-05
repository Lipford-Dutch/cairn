require "uri"

# Production settings that come from the environment (M12), checked at boot
# so a missing one stops the server with a sentence saying what to set,
# rather than failing on the first request. The image is built with
# SECRET_KEY_BASE_DUMMY set, when none of them is needed.
# Plain Ruby, loaded from config/application.rb.
module Cairn
  module Deployment
    class Missing < StandardError; end

    def self.building?(env = ENV)
      env["SECRET_KEY_BASE_DUMMY"].present?
    end

    # The key that signs cookies and sessions: SECRET_KEY_BASE, at least 64
    # characters (openssl rand -hex 64 makes 128). There is no master key and
    # no credentials file.
    def self.secret_key_base(env = ENV)
      return if building?(env)
      key = env["SECRET_KEY_BASE"].to_s.strip
      raise Missing, "Set SECRET_KEY_BASE to a long random value (openssl rand -hex 64)" if key.length < 64
      key
    end

    # The largest file anyone may upload, in megabytes: CAIRN_MAX_FILE_MB, 25
    # unless set. Checked in every environment.
    def self.max_file_mb(env = ENV)
      value = env.fetch("CAIRN_MAX_FILE_MB", "25").to_s.strip
      mb = Integer(value, 10, exception: false)
      raise Missing, "Set CAIRN_MAX_FILE_MB to a whole number of megabytes, 1 or more, such as 25 (it is #{value.inspect})" unless mb&.positive?
      mb
    end

    # Is Cairn reached over https? Yes unless CAIRN_URL says http://, which is for
    # trying the image on your own computer (http://localhost:3000). Then
    # cookies are not marked secure and links and redirects say http.
    def self.https?(env = ENV)
      building?(env) || !env["CAIRN_URL"].to_s.strip.match?(%r{\Ahttp://}i)
    end

    # The host names the app answers to: CAIRN_URL's, and any in CAIRN_HOSTS
    # (comma-separated). Every other Host header is refused.
    def self.hosts(env = ENV)
      return [] if building?(env)
      url = env["CAIRN_URL"].to_s.strip
      host = URI.parse(url).host if url.match?(%r{\Ahttps?://}i)
      raise Missing, "Set CAIRN_URL to this install's address, for example https://cairn.example.org" if host.blank?
      [ host, *env["CAIRN_HOSTS"].to_s.split(",").map(&:strip).reject(&:empty?) ].uniq
    rescue URI::InvalidURIError
      raise Missing, "CAIRN_URL is not an address: #{url}"
    end
  end
end
