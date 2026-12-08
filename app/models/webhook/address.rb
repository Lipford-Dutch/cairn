require "ipaddr"
require "resolv"

# Where a webhook may deliver (v0.4): an http or https address, with no user
# or password in it, whose host is not on a private, loopback, link-local or
# otherwise internal network. Checked when the webhook is saved (the host as
# written) and again before each delivery (every address the name resolves
# to), and the delivery connects to the address that was checked, so a name
# cannot be pointed somewhere internal between the two.
#
# CAIRN_ALLOW_LOCAL_WEBHOOKS=1 lifts the network rule, for trying webhooks
# against an app on the same machine or in tests.
module Webhook::Address
  BLOCKED = %w[
    0.0.0.0/8 10.0.0.0/8 100.64.0.0/10 127.0.0.0/8 169.254.0.0/16 172.16.0.0/12 192.0.0.0/24
    192.0.2.0/24 192.168.0.0/16 198.18.0.0/15 198.51.100.0/24 203.0.113.0/24 224.0.0.0/4 240.0.0.0/4
    255.255.255.255/32 ::/128 ::1/128 fc00::/7 fe80::/10 ff00::/8 64:ff9b::/96 2001:db8::/32
  ].map { |range| IPAddr.new(range) }.freeze
  BLOCKED_NAMES = /\A(localhost|.*\.localhost|.*\.local|.*\.internal|metadata\.google\.internal)\z/i

  class Refused < StandardError; end

  module_function

  def local_allowed?
    ENV["CAIRN_ALLOW_LOCAL_WEBHOOKS"] == "1"
  end

  # A sentence saying why url is not a webhook address, or nil when it is.
  def problem_with(url)
    uri = URI.parse(url.to_s)
    return "must start with http:// or https://" unless uri.is_a?(URI::HTTP) && %w[ http https ].include?(uri.scheme&.downcase)
    return "must name a host" if uri.host.blank?
    return "must not carry a user name or password" if uri.userinfo.present?
    return if local_allowed?
    return "must not point at this machine or a private network" if internal_host?(uri.host)

    nil
  rescue URI::InvalidURIError
    "is not a web address"
  end

  # The address to connect to for host: the first it resolves to, after
  # checking none of them is internal. Raises Refused.
  def resolve!(host)
    host = host.to_s.delete_prefix("[").delete_suffix("]")
    addresses = ip?(host) ? [ host ] : Resolv.getaddresses(host)
    raise Refused, "#{host} does not resolve" if addresses.empty?
    if !local_allowed? && (BLOCKED_NAMES.match?(host) || addresses.any? { |address| internal_ip?(address) })
      raise Refused, "#{host} is on this machine or a private network"
    end

    addresses.first
  end

  def internal_host?(host)
    host = host.to_s.delete_prefix("[").delete_suffix("]")
    BLOCKED_NAMES.match?(host) || (ip?(host) && internal_ip?(host)) || numeric_trick?(host)
  end

  def internal_ip?(address)
    ip = IPAddr.new(address)
    ip = ip.native if ip.ipv6? && ip.ipv4_mapped?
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
end
