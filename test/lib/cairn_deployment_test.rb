require "test_helper"
require "open3"

# Cairn::Deployment: the production settings read from the environment.
class CairnDeploymentTest < ActiveSupport::TestCase
  KEY = "a" * 64

  test "SECRET_KEY_BASE is required and long" do
    assert_equal KEY, Cairn::Deployment.secret_key_base("SECRET_KEY_BASE" => KEY)
    [ nil, "", "short" ].each do |key|
      assert_raises(Cairn::Deployment::Missing) { Cairn::Deployment.secret_key_base("SECRET_KEY_BASE" => key) }
    end
  end

  test "base_url is CAIRN_URL without a trailing slash, or nil when it is not an address" do
    assert_equal "https://cairn.example.org", Cairn::Deployment.base_url("CAIRN_URL" => " https://cairn.example.org/ ")
    assert_equal "http://localhost:3000/cairn", Cairn::Deployment.base_url("CAIRN_URL" => "http://localhost:3000/cairn")
    [ nil, "", "cairn.example.org", "ftp://cairn.example.org", "https://", "https://x.org/?a=1", "https://bad host" ].each do |url|
      assert_nil Cairn::Deployment.base_url("CAIRN_URL" => url), url.inspect
    end
  end

  test "hosts are CAIRN_URL's and CAIRN_HOSTS'" do
    assert_equal [ "cairn.example.org" ], Cairn::Deployment.hosts("CAIRN_URL" => "https://cairn.example.org")
    assert_equal [ "cairn.example.org", "cairn.internal", "10.0.0.5" ],
      Cairn::Deployment.hosts("CAIRN_URL" => "https://cairn.example.org/", "CAIRN_HOSTS" => " cairn.internal, 10.0.0.5 ,")
    [ nil, "", "cairn.example.org", "ftp://cairn.example.org", "https://" ].each do |url|
      assert_raises(Cairn::Deployment::Missing, url.inspect) { Cairn::Deployment.hosts("CAIRN_URL" => url) }
    end
  end

  test "https unless CAIRN_URL is http://" do
    assert Cairn::Deployment.https?("CAIRN_URL" => "https://cairn.example.org")
    assert_not Cairn::Deployment.https?("CAIRN_URL" => "http://localhost:3000")
  end

  test "CAIRN_MAX_FILE_MB is a whole number of megabytes, 25 unless set" do
    assert_equal 25, Cairn::Deployment.max_file_mb({})
    assert_equal 100, Cairn::Deployment.max_file_mb("CAIRN_MAX_FILE_MB" => " 100 ")
    [ "abc", "", "0", "-5", "2.5", "0x10" ].each do |value|
      error = assert_raises(Cairn::Deployment::Missing, value) { Cairn::Deployment.max_file_mb("CAIRN_MAX_FILE_MB" => value) }
      assert_match(/\ASet CAIRN_MAX_FILE_MB to a whole number of megabytes/, error.message)
    end
  end

  test "a CAIRN_TRUSTED_PROXIES entry that is not an address or range is a sentence" do
    assert_equal 3, Cairn::ClientIp.trusted_proxies("CAIRN_TRUSTED_PROXIES" => "10.0.0.0/8").size
    [ "not-an-ip", "10.0.0.0/8, 300.1.1.1", "10.0.0.0/99" ].each do |value|
      error = assert_raises(Cairn::Deployment::Missing, value) { Cairn::ClientIp.trusted_proxies("CAIRN_TRUSTED_PROXIES" => value) }
      assert_match(/\ACAIRN_TRUSTED_PROXIES holds ".+", which is not an address or range/, error.message)
    end
  end

  test "the app stops at start with the sentence, for either setting" do
    { "CAIRN_MAX_FILE_MB" => "abc", "CAIRN_TRUSTED_PROXIES" => "not-an-ip" }.each do |name, value|
      _, err, status = Open3.capture3({ "RAILS_ENV" => "test", name => value }, RbConfig.ruby, Rails.root.join("bin/rails").to_s,
        "runner", "puts 1", chdir: Rails.root.to_s)
      assert_not status.success?
      assert_match(/#{name}.*\(Cairn::Deployment::Missing\)/, err)
    end
  end

  test "building the image needs none of them" do
    building = { "SECRET_KEY_BASE_DUMMY" => "1" }
    assert_nil Cairn::Deployment.secret_key_base(building)
    assert_equal [], Cairn::Deployment.hosts(building)
    assert Cairn::Deployment.https?(building)
  end
end
