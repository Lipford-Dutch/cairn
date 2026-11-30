require "test_helper"

# Cairn::Deployment: the production settings read from the environment.
class CairnDeploymentTest < ActiveSupport::TestCase
  KEY = "a" * 64

  test "SECRET_KEY_BASE is required and long" do
    assert_equal KEY, Cairn::Deployment.secret_key_base("SECRET_KEY_BASE" => KEY)
    [ nil, "", "short" ].each do |key|
      assert_raises(Cairn::Deployment::Missing) { Cairn::Deployment.secret_key_base("SECRET_KEY_BASE" => key) }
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

  test "building the image needs none of them" do
    building = { "SECRET_KEY_BASE_DUMMY" => "1" }
    assert_nil Cairn::Deployment.secret_key_base(building)
    assert_equal [], Cairn::Deployment.hosts(building)
    assert Cairn::Deployment.https?(building)
  end
end
