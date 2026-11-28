require "test_helper"
require "open3"

# The production environment as the Docker image runs it (M12), in a
# subprocess with its own data folder: secrets from the environment, HTTPS
# assumed behind the proxy, secure cookies, allowed hosts, and the visitor's
# address taken from the tunnel.
class ProductionSettingsTest < ActiveSupport::TestCase
  PROBE = Rails.root.join("test/test_helpers/production_probe.rb").to_s

  setup do
    @data = Dir.mktmpdir("pmb-production")
    @env = { "RAILS_ENV" => "production", "PMB_DATA" => @data, "SECRET_KEY_BASE" => SecureRandom.hex(64),
      "PMB_URL" => "https://pmb.example.org", "PMB_TUNNEL" => "cloudflare", "SOLID_QUEUE_IN_PUMA" => nil }
  end

  teardown { FileUtils.rm_rf(@data) }

  def rails(*args, env: @env)
    Open3.capture3(env, RbConfig.ruby, Rails.root.join("bin/rails").to_s, *args, chdir: Rails.root.to_s)
  end

  test "production will not start without SECRET_KEY_BASE or PMB_URL" do
    _, err, status = rails("runner", "1", env: @env.merge("SECRET_KEY_BASE" => nil))
    assert_not status.success?
    assert_match(/Set SECRET_KEY_BASE/, err)

    _, err, status = rails("runner", "1", env: @env.merge("SECRET_KEY_BASE" => "short"))
    assert_not status.success?
    assert_match(/Set SECRET_KEY_BASE/, err)

    _, err, status = rails("runner", "1", env: @env.merge("PMB_URL" => nil))
    assert_not status.success?
    assert_match(/Set PMB_URL/, err)
  end

  test "behind the tunnel: https, secure cookies, allowed hosts and the visitor's address" do
    _, err, status = rails("db:prepare")
    assert status.success?, err
    out, err, status = rails("runner", PROBE)
    assert status.success?, err
    seen = JSON.parse(out.lines.last)

    assert_equal 200, seen["sign_in_page"], "no redirect: the proxy speaks https"
    assert_match(/max-age=/, seen["hsts"])
    assert seen["page_cookies"].any?, "the sign-in page sets a cookie"
    seen["page_cookies"].each { |cookie| assert_match(/; secure/i, cookie) }

    assert_equal 302, seen["signed_in"]
    cookie = seen["session_cookie"]
    assert_match(/; secure/i, cookie)
    assert_match(/; httponly/i, cookie)
    assert_match(/; samesite=lax/i, cookie)
    assert_match(/; expires=/i, cookie)
    assert_equal "203.0.113.5", seen["session_ip"]

    assert_equal 403, seen["other_host"], "a Host other than PMB_URL's is refused"
    assert_equal 200, seen["health_on_localhost"], "the health check answers on any host"
  end

  test "the image takes everything from the environment: no credentials file" do
    assert_not File.exist?(Rails.root.join("config/credentials.yml.enc"))
  end
end
