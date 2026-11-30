require "test_helper"

# Behind the tunnel every request comes from cloudflared on 127.0.0.1. The
# sign-in rate limit must still count each visitor apart, by the address
# Cloudflare saw, and nobody else may choose that address.
class ClientIpTest < ActionDispatch::IntegrationTest
  setup do
    @before, ENV["CAIRN_TUNNEL"] = ENV["CAIRN_TUNNEL"], "cloudflare"
    @member = members(:person)
  end

  teardown { ENV["CAIRN_TUNNEL"] = @before }

  def attempt(password, **env)
    post session_path, params: { email_address: @member.email_address, password: password }, env: env
  end

  def limited?
    follow_redirect!
    css_select(".flash--alert").text.include?("Too many attempts")
  end

  test "each visitor through the tunnel has their own sign-in limit" do
    10.times { attempt "wrong", "HTTP_CF_CONNECTING_IP" => "203.0.113.1" }
    attempt "wrong", "HTTP_CF_CONNECTING_IP" => "203.0.113.1"
    assert limited?

    attempt "password123", "HTTP_CF_CONNECTING_IP" => "203.0.113.2"
    assert_redirected_to root_url
    assert_equal "203.0.113.2", @member.sessions.order(:id).last.ip_address
  end

  test "a request not from this machine cannot pick its address" do
    10.times { |i| attempt "wrong", "REMOTE_ADDR" => "172.17.0.1", "HTTP_CF_CONNECTING_IP" => "203.0.113.#{i}" }
    attempt "wrong", "REMOTE_ADDR" => "172.17.0.1", "HTTP_CF_CONNECTING_IP" => "203.0.113.99", "HTTP_X_FORWARDED_FOR" => "198.51.100.5"
    assert limited?, "all eleven counted against 172.17.0.1"
  end

  test "a client reaching the app directly cannot choose its address with X-Forwarded-For" do
    10.times { |i| attempt "wrong", "REMOTE_ADDR" => "198.51.100.9", "HTTP_X_FORWARDED_FOR" => "203.0.113.#{i}" }
    attempt "wrong", "REMOTE_ADDR" => "198.51.100.9", "HTTP_X_FORWARDED_FOR" => "203.0.113.50"
    assert limited?
  end
end
