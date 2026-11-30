# Email settings, from environment variables (M10). With no CAIRN_SMTP_HOST,
# email is off: nothing is queued and nothing errors.
#
#   CAIRN_SMTP_HOST      the mail server; unset turns email off
#   CAIRN_SMTP_PORT      default 587
#   CAIRN_SMTP_USERNAME  and CAIRN_SMTP_PASSWORD, when the server wants a login
#   CAIRN_SMTP_FROM      the sender, default cairn@ the server's domain
#   CAIRN_SMTP_TLS       starttls (default), tls (implicit, usually port 465) or none
#   CAIRN_URL            this install's address, for links in email and push
#
# Read on every use, so a test can point them at a fake server.
module Cairn
  module Smtp
    TLS_MODES = %w[ starttls tls none ].freeze

    def self.configured?
      ENV["CAIRN_SMTP_HOST"].to_s.strip.present?
    end

    # The settings for ActionMailer's :smtp delivery method.
    def self.settings
      host = ENV.fetch("CAIRN_SMTP_HOST").strip
      tls = ENV.fetch("CAIRN_SMTP_TLS", "starttls").strip.downcase
      raise ArgumentError, "CAIRN_SMTP_TLS must be one of #{TLS_MODES.join(", ")}" unless TLS_MODES.include?(tls)

      {
        address: host,
        port: Integer(ENV.fetch("CAIRN_SMTP_PORT", tls == "tls" ? "465" : "587")),
        user_name: ENV["CAIRN_SMTP_USERNAME"].presence,
        password: ENV["CAIRN_SMTP_PASSWORD"].presence,
        authentication: (ENV["CAIRN_SMTP_USERNAME"].present? ? :plain : nil),
        enable_starttls_auto: tls == "starttls",
        tls: tls == "tls",
        open_timeout: 10,
        read_timeout: 10
      }.compact
    end

    def self.from
      ENV["CAIRN_SMTP_FROM"].presence || "cairn@#{ENV.fetch("CAIRN_SMTP_HOST", "localhost").strip.sub(/\A(smtp|mail)\./, "")}"
    end

    # This install's own address, for links that leave the app.
    def self.app_url
      ENV["CAIRN_URL"].presence || "http://localhost:3000"
    end
  end
end
