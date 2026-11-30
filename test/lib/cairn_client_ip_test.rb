require "test_helper"

# Cairn::ClientIp on its own: which requests may name the visitor.
class CairnClientIpTest < ActiveSupport::TestCase
  def forwarded_for(tunnel:, peer:, cf: nil, xff: nil, trusted: Cairn::ClientIp::LOOPBACK)
    seen = nil
    app = Cairn::ClientIp.new(->(env) { seen = env["HTTP_X_FORWARDED_FOR"]; [ 200, {}, [] ] }, tunnel: tunnel, trusted_proxies: trusted)
    env = { "REMOTE_ADDR" => peer }
    env["HTTP_CF_CONNECTING_IP"] = cf if cf
    env["HTTP_X_FORWARDED_FOR"] = xff if xff
    app.call(env)
    seen
  end

  test "through the tunnel, Cloudflare's address replaces whatever was forwarded" do
    assert_equal "203.0.113.7", forwarded_for(tunnel: true, peer: "127.0.0.1", cf: "203.0.113.7", xff: "10.0.0.1, 203.0.113.7")
    assert_equal "2001:db8::1", forwarded_for(tunnel: true, peer: "::1", cf: "2001:db8::1")
  end

  test "CF-Connecting-IP is ignored unless the peer is this machine" do
    assert_nil forwarded_for(tunnel: true, peer: "172.17.0.1", cf: "203.0.113.7")
    assert_nil forwarded_for(tunnel: true, peer: "203.0.113.9", cf: "203.0.113.7")
  end

  test "CF-Connecting-IP is ignored without CAIRN_TUNNEL=cloudflare" do
    assert_nil forwarded_for(tunnel: false, peer: "127.0.0.1", cf: "203.0.113.7")
  end

  test "forwarding headers from a peer that is not a trusted proxy are dropped" do
    assert_nil forwarded_for(tunnel: false, peer: "198.51.100.9", xff: "203.0.113.7")
    assert_equal "203.0.113.7", forwarded_for(tunnel: false, peer: "127.0.0.1", xff: "203.0.113.7")
    trusted = Cairn::ClientIp.trusted_proxies("CAIRN_TRUSTED_PROXIES" => "172.17.0.0/16")
    assert_equal "203.0.113.7", forwarded_for(tunnel: false, peer: "172.17.0.1", xff: "203.0.113.7", trusted: trusted)
  end

  test "a CF-Connecting-IP that is not an address is ignored" do
    assert_equal "198.51.100.1", forwarded_for(tunnel: true, peer: "127.0.0.1", cf: "not-an-ip", xff: "198.51.100.1")
  end

  test "trusted proxies are loopback and CAIRN_TRUSTED_PROXIES" do
    assert_equal Cairn::ClientIp::LOOPBACK, Cairn::ClientIp.trusted_proxies({})
    proxies = Cairn::ClientIp.trusted_proxies("CAIRN_TRUSTED_PROXIES" => "172.17.0.1, 10.1.0.0/16")
    assert proxies.any? { |range| range.include?(IPAddr.new("10.1.2.3")) }
    assert_not proxies.any? { |range| range.include?(IPAddr.new("192.168.1.1")) }, "private ranges are not trusted by default"
  end

  test "the app trusts only these proxies" do
    assert_equal Cairn::ClientIp.trusted_proxies, Rails.application.config.action_dispatch.trusted_proxies
  end

  test "tunnel mode is CAIRN_TUNNEL=cloudflare" do
    assert Cairn::ClientIp.tunnel?("CAIRN_TUNNEL" => "cloudflare")
    assert_not Cairn::ClientIp.tunnel?({})
  end
end
