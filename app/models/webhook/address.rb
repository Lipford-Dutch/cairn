require "ipaddr"
require "resolv"
require "net/http"

# Where a webhook may deliver (v0.4+): an http or https address, with no user
# or password in it, whose host is not on a private, loopback, link-local or
# otherwise internal network. Checked when the webhook is saved (the host as
# written) and again before each delivery (every address the name resolves
# to), and the delivery connects to the address that was checked, so a name
# cannot be pointed somewhere internal between the two.
#
# CAIRN_ALLOW_LOCAL_WEBHOOKS=1 lifts the private-network rule (for local
# testing). CAIRN_WEBHOOK_ALLOW accepts a comma-separated list of CIDRs or
# hostnames (e.g. LAN or Tailscale targets). Cloud metadata IPs and hostnames
# are ALWAYS blocked even when CAIRN_WEBHOOK_ALLOW or CAIRN_ALLOW_LOCAL_WEBHOOKS
# is set.
module Webhook::Address
  BLOCKED = %w[
    0.0.0.0/8 10.0.0.0/8 100.64.0.0/10 127.0.0.0/8 169.254.0.0/16 172.16.0.0/12 192.0.0.0/24
    192.0.2.0/24 192.168.0.0/16 198.18.0.0/15 198.51.100.0/24 203.0.113.0/24 224.0.0.0/4 240.0.0.0/4
    255.255.255.255/32 ::/96 ::ffff:0:0:0/96 fc00::/7 fe80::/10 fec0::/10 ff00::/8 64:ff9b::/96 64:ff9b:1::/48 2001::/32 2001:db8::/32 2002::/16
  ].map { |range| IPAddr.new(range) }.freeze
  BLOCKED_NAMES = /\A(localhost|.*\.localhost|.*\.local|.*\.internal|metadata\.google\.internal)\z/i

  # Where clouds serve an instance its metadata and credentials: never reachable
  # even with CAIRN_WEBHOOK_ALLOW. All of IPv4 link-local (most clouds'
  # metadata, and AWS's container credentials), AWS over IPv6 (fd00:ec2::/32),
  # Google over IPv6, Alibaba, Azure's WireServer and Oracle's older address.
  ALWAYS_BLOCKED_IPS = %w[
    169.254.0.0/16
    fd00:ec2::/32
    fd20:ce::254/128
    100.100.100.200/32
    168.63.129.16/32
    192.0.0.192/32
  ].map { |range| IPAddr.new(range) }.freeze
  ALWAYS_BLOCKED_NAMES = /\Ametadata\.(google\.internal|goog)\.?\z/i

  # IPv6 ranges that carry an IPv4 address, and which of the 16 bytes may hold
  # it: IPv4-compatible, NAT64's well-known range, 6to4, and NAT64's local
  # range. A network cuts that last one (RFC 8215) into a prefix of its own, of
  # 48, 56, 64 or 96 bits, and each puts the address elsewhere, around the
  # unused byte 8 (RFC 6052, 2.2). Which one is not to be seen, so all are read.
  CARRIES_IPV4 = {
    "::/96" => [ [ 12, 13, 14, 15 ] ],
    "64:ff9b::/96" => [ [ 12, 13, 14, 15 ] ],
    "2002::/16" => [ [ 2, 3, 4, 5 ] ],
    "64:ff9b:1::/48" => [ [ 6, 7, 9, 10 ], [ 7, 9, 10, 11 ], [ 9, 10, 11, 12 ], [ 12, 13, 14, 15 ] ]
  }.transform_keys { |range| IPAddr.new(range) }.freeze

  # An address that could not be connected to at all: nothing was sent.
  UNREACHED = [ Errno::EHOSTUNREACH, Errno::ENETUNREACH, Errno::EADDRNOTAVAIL, Errno::ECONNREFUSED, Net::OpenTimeout ].freeze
  MAX_TRIED = 2

  class Refused < StandardError; end

  module_function

  def local_allowed?
    ENV["CAIRN_ALLOW_LOCAL_WEBHOOKS"] == "1"
  end

  def allowlist
    ENV["CAIRN_WEBHOOK_ALLOW"].to_s.split(",").map(&:strip).reject(&:blank?)
  end

  # A sentence saying why url is not a webhook address, or nil when it is.
  def problem_with(url)
    uri = URI.parse(url.to_s)
    return "must start with http:// or https://" unless uri.is_a?(URI::HTTP) && %w[ http https ].include?(uri.scheme&.downcase)
    return "must name a host" if uri.host.blank?
    return "must not carry a user name or password" if uri.userinfo.present?
    return "must not point at a cloud metadata address" if always_blocked_host?(uri.host)
    return if local_allowed? || allowed_by_config?(uri.host)
    return "must not point at this machine or a private network" if internal_host?(uri.host)

    nil
  rescue URI::InvalidURIError
    "is not a web address"
  end

  # The addresses to connect to for host (see #reach), after
  # checking none of them is internal (or explicitly allowed) and none is a
  # cloud metadata address. Raises Refused.
  def resolve!(host)
    host = strip_brackets(host)
    raise Refused, "#{host} points at a cloud metadata address" if always_blocked_host?(host)

    addresses = ip?(host) ? [ host ] : Resolv.getaddresses(host)
    raise Refused, "#{host} does not resolve" if addresses.empty?
    if addresses.any? { |address| always_blocked_ip?(address) }
      raise Refused, "#{host} points at a cloud metadata address"
    end

    unless local_allowed?
      host_allowed = allowed_by_config?(host)
      if BLOCKED_NAMES.match?(host) && !host_allowed
        raise Refused, "#{host} is on this machine or a private network"
      end
      if addresses.any? { |address| internal_ip?(address) && !host_allowed && !allowed_by_config?(address) }
        raise Refused, "#{host} is on this machine or a private network"
      end
    end

    addresses
  end

  # Gives the block one address after another until one can be connected to:
  # two at most, as someone may be waiting, and one of each family when there
  # are both. A computer may have an IPv6 address and no way out over it.
  def reach(addresses)
    first, second = addresses.partition { |address| address.include?(":") == addresses.first.include?(":") }
    tries = first.zip(second).flatten.compact | second
    tries.first(MAX_TRIED).each_with_index do |address, index|
      return yield(address)
    rescue *UNREACHED
      raise if index + 1 == [ tries.size, MAX_TRIED ].min
    end
  end

  def always_blocked_host?(host)
    host = strip_brackets(host)
    ALWAYS_BLOCKED_NAMES.match?(host) || (ip?(host) && always_blocked_ip?(host))
  end

  def always_blocked_ip?(address)
    ip = normalize_ip(address)
    [ ip, *carried_ipv4s(ip) ].any? do |candidate|
      ALWAYS_BLOCKED_IPS.any? { |range| range.family == candidate.family && range.include?(candidate) }
    end
  rescue IPAddr::InvalidAddressError
    true
  end

  def allowed_by_config?(host_or_ip)
    entries = allowlist
    return false if entries.empty?

    target = strip_brackets(host_or_ip)
    return false if always_blocked_host?(target)

    if ip?(target)
      ip = normalize_ip(target)
      entries.any? do |entry|
        range = parse_ip_range(entry)
        range && range.family == ip.family && range.include?(ip)
      end
    else
      lowered = target.downcase
      entries.any? do |entry|
        next false if parse_ip_range(entry)

        pattern = entry.downcase
        if pattern.start_with?("*.")
          suffix = pattern.delete_prefix("*")
          lowered.end_with?(suffix) && lowered.length > suffix.length
        else
          lowered == pattern
        end
      end
    end
  end

  def internal_host?(host)
    host = strip_brackets(host)
    BLOCKED_NAMES.match?(host) || (ip?(host) && internal_ip?(host)) || numeric_trick?(host)
  end

  def internal_ip?(address)
    ip = normalize_ip(address)
    BLOCKED.any? { |range| range.family == ip.family && range.include?(ip) }
  rescue IPAddr::InvalidAddressError
    true
  end

  def ip?(host)
    IPAddr.new(host)
    true
  rescue IPAddr::InvalidAddressError
    false
  end

  # Hosts like 2130706433, 0x7f000001 or 017700000001, which some resolvers
  # read as an IPv4 address.
  def numeric_trick?(host)
    host.match?(/\A(0x[0-9a-f]+|\d+)(\.(0x[0-9a-f]+|\d+)){0,3}\z/i) && !ip?(host)
  end

  def strip_brackets(host)
    host.to_s.delete_prefix("[").delete_suffix("]")
  end

  def normalize_ip(address)
    ip = IPAddr.new(address)
    ip.ipv6? && ip.ipv4_mapped? ? ip.native : ip
  end

  # The IPv4 addresses an IPv6 one may lead to by translation.
  def carried_ipv4s(ip)
    return [] unless ip.ipv6?

    _, places = CARRIES_IPV4.find { |range, _| range.include?(ip) }
    bytes = ip.hton.bytes
    Array(places).map { |place| IPAddr.new_ntoh(bytes.values_at(*place).pack("C4")) }
  end

  def parse_ip_range(entry)
    IPAddr.new(entry)
  rescue IPAddr::InvalidAddressError
    nil
  end
end
