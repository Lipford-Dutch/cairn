# Where Link v1 may send (SPEC §3.2, §3.3): the origin rules for a peer's
# addresses, and the SSRF guard, which is Cairn's webhook guard
# (Webhook::Address) with the connection's own allow_private in place of the
# install-wide override. Cloud metadata addresses are refused even then.
module Link::Address
  class Refused < StandardError; end

  ORIGIN = %r{\A(?:https://[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)*(?::[0-9]{1,5})?|http://(?:localhost|127\.0\.0\.1|\[::1\])(?::[0-9]{1,5})?)\z}
  SERVER_ORIGIN = %r{\Ahttps?://(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)*|\[[0-9a-f:.]+\])(?::[0-9]{1,5})?\z}
  DEVELOPMENT = %r{\Ahttp://(?:localhost|127\.0\.0\.1|\[::1\])(?::[0-9]{1,5})?\z}

  module_function

  # A browser-facing origin: https://host[:port], lowercase, nothing after;
  # http:// only for this machine, in development.
  def origin?(value)
    value.is_a?(String) && ORIGIN.match?(value)
  end

  def development?(value)
    DEVELOPMENT.match?(value.to_s)
  end

  def server_origin?(value)
    value.is_a?(String) && SERVER_ORIGIN.match?(value)
  end

  # Does reaching origin (or a server_origin) need the owner's allow_private?
  # Plain http, this machine, and private or internal hosts do.
  def private?(value)
    uri = URI.parse(value.to_s)
    uri.scheme == "http" || Webhook::Address.internal_host?(uri.host.to_s)
  rescue URI::InvalidURIError
    true
  end

  # The addresses to connect to for host (Webhook::Address.reach), after the checks. Raises Refused.
  # The install-wide CAIRN_ALLOW_LOCAL_WEBHOOKS and CAIRN_WEBHOOK_ALLOW do not
  # apply: only the connection's allow_private lets a private address through.
  def resolve!(host, allow_private:)
    host = Webhook::Address.strip_brackets(host)
    raise Refused, "#{host} points at a cloud metadata address" if Webhook::Address.always_blocked_host?(host)
    raise Refused, "#{host} is on this machine or a private network" if !allow_private && Webhook::Address.internal_host?(host)

    addresses = Webhook::Address.ip?(host) ? [ host ] : Resolv.getaddresses(host)
    raise Refused, "#{host} does not resolve" if addresses.empty?
    raise Refused, "#{host} points at a cloud metadata address" if addresses.any? { |address| Webhook::Address.always_blocked_ip?(address) }
    if !allow_private && addresses.any? { |address| Webhook::Address.internal_ip?(address) }
      raise Refused, "#{host} is on this machine or a private network"
    end

    addresses
  end
end
