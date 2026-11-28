require "test_helper"

# Pmb::Deployment: the production settings read from the environment.
class PmbDeploymentTest < ActiveSupport::TestCase
  KEY = "a" * 64

  test "SECRET_KEY_BASE is required and long" do
    assert_equal KEY, Pmb::Deployment.secret_key_base("SECRET_KEY_BASE" => KEY)
    [ nil, "", "short" ].each do |key|
      assert_raises(Pmb::Deployment::Missing) { Pmb::Deployment.secret_key_base("SECRET_KEY_BASE" => key) }
    end
  end

  test "hosts are PMB_URL's and PMB_HOSTS'" do
    assert_equal [ "pmb.example.org" ], Pmb::Deployment.hosts("PMB_URL" => "https://pmb.example.org")
    assert_equal [ "pmb.example.org", "pmb.internal", "10.0.0.5" ],
      Pmb::Deployment.hosts("PMB_URL" => "https://pmb.example.org/", "PMB_HOSTS" => " pmb.internal, 10.0.0.5 ,")
    [ nil, "", "pmb.example.org", "ftp://pmb.example.org", "https://" ].each do |url|
      assert_raises(Pmb::Deployment::Missing, url.inspect) { Pmb::Deployment.hosts("PMB_URL" => url) }
    end
  end

  test "https unless PMB_URL is http://" do
    assert Pmb::Deployment.https?("PMB_URL" => "https://pmb.example.org")
    assert_not Pmb::Deployment.https?("PMB_URL" => "http://localhost:3000")
  end

  test "building the image needs none of them" do
    building = { "SECRET_KEY_BASE_DUMMY" => "1" }
    assert_nil Pmb::Deployment.secret_key_base(building)
    assert_equal [], Pmb::Deployment.hosts(building)
    assert Pmb::Deployment.https?(building)
  end
end
