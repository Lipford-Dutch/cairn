require "ipaddr"

# Who is really asking, behind a proxy (M12). Rails' RemoteIp takes the
# visitor's address from X-Forwarded-For whoever sent it, so a client that
# reaches the app directly could choose its own address and with it its
# sign-in rate limit bucket. This runs first and decides:
#
# - A request whose peer is not a trusted proxy (this machine, or one named in
#   CAIRN_TRUSTED_PROXIES) has its forwarding headers removed, so its address is
#   its peer's.
# - With CAIRN_TUNNEL=cloudflare, a request from this machine that carries
#   CF-Connecting-IP is taken to be from that address. In the compose file
#   cloudflared shares the app's network and connects from 127.0.0.1, and
#   nothing else can connect from there.
#
# Plain Ruby, loaded from config/application.rb.
module Cairn
  class ClientIp
    LOOPBACK = [ IPAddr.new("127.0.0.0/8"), IPAddr.new("::1") ].freeze
    FORWARDING_HEADERS = %w[ HTTP_X_FORWARDED_FOR HTTP_FORWARDED HTTP_CLIENT_IP HTTP_X_REAL_IP
      HTTP_X_FORWARDED_HOST HTTP_X_FORWARDED_PROTO HTTP_X_FORWARDED_PORT ].freeze

    # Loopback and the comma-separated addresses or ranges in
    # CAIRN_TRUSTED_PROXIES; one that is neither stops the start with a sentence.
    def self.trusted_proxies(env = ENV)
      LOOPBACK + env["CAIRN_TRUSTED_PROXIES"].to_s.split(",").map(&:strip).reject(&:empty?).map do |range|
        IPAddr.new(range)
      rescue IPAddr::Error
        raise Cairn::Deployment::Missing,
          "CAIRN_TRUSTED_PROXIES holds #{range.inspect}, which is not an address or range; use addresses or ranges separated by commas, such as 10.0.0.0/8"
      end
    end

    def self.tunnel?(env = ENV)
      env["CAIRN_TUNNEL"].to_s.strip.downcase == "cloudflare"
    end

    # tunnel: true or false, or nil to read CAIRN_TUNNEL on each request.
    def initialize(app, tunnel: nil, trusted_proxies: self.class.trusted_proxies)
      @app, @tunnel, @trusted = app, tunnel, trusted_proxies
    end

    def call(env)
      peer = ip(env["REMOTE_ADDR"])
      if peer.nil? || !within?(@trusted, peer)
        FORWARDING_HEADERS.each { |name| env.delete(name) }
      elsif tunnel? && within?(LOOPBACK, peer) && (visitor = ip(env["HTTP_CF_CONNECTING_IP"]))
        env["HTTP_X_FORWARDED_FOR"] = visitor.to_s
        env.delete("HTTP_FORWARDED")
      end
      @app.call(env)
    end

    private
      def tunnel?
        @tunnel.nil? ? self.class.tunnel? : @tunnel
      end

      def within?(ranges, ip)
        ranges.any? { |range| range.include?(ip) }
      end

      def ip(value)
        IPAddr.new(value.to_s.strip)
      rescue IPAddr::Error
        nil
      end
  end
end
