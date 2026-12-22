require "test_helper"

# Link v1 conformance (SPEC §12): the copied contract's every valid fixture
# passes and every invalid one fails, and Cairn's Standard Webhooks signer
# and verifier reproduce every vector, with the vector's clock.
class Link::ContractTest < ActiveSupport::TestCase
  test "every valid fixture passes its schema and every invalid one fails" do
    valid = Dir[LINK_FIXTURES.join("valid/*/*.json")]
    invalid = Dir[LINK_FIXTURES.join("invalid/*/*.json")]
    assert valid.size >= 30 && invalid.size >= 50, "the fixtures were copied"
    valid.each do |path|
      schema = File.basename(File.dirname(path))
      assert_empty Link::Schema.errors(schema, JSON.parse(File.read(path))), path
    end
    invalid.each do |path|
      schema = File.basename(File.dirname(path))
      assert_not Link::Schema.valid?(schema, JSON.parse(File.read(path))), "#{path} should be refused"
    end
  end

  test "threads that check a document first at once all get the right answer" do
    path = Dir[LINK_FIXTURES.join("valid/rapport-cairn-project-create-request/*.json")].min
    document = JSON.parse(File.read(path))
    original = JSONSchemer.method(:schema)
    # Makes the threads meet while the schema's $refs are resolved.
    JSONSchemer.define_singleton_method(:schema) { |*args, **options| sleep(0.005) && original.call(*args, **options) }
    Link::Schema.instance_variable_set(:@schemers, nil)
    Link::Schema.schemer("rapport-cairn-project-create-request")
    threads = Array.new(8) { Thread.new { Link::Schema.errors("rapport-cairn-project-create-request", document) } }
    threads.each { |thread| thread.report_on_exception = false }
    assert_empty threads.flat_map(&:value)
    assert_empty Link::Schema.errors("rapport-cairn-project-create-request", document)
  ensure
    JSONSchemer.define_singleton_method(:schema, original) if original
    Link::Schema.instance_variable_set(:@schemers, nil)
  end

  test "all fifteen Standard Webhooks vectors sign and verify as expected" do
    vectors = link_fixture("signing/standard-webhooks-vectors.json")["vectors"]
    assert_equal 15, vectors.size
    vectors.each do |vector|
      headers = vector["headers"]
      assert_equal vector["expected_signature"],
        Link::Signature.sign(vector["secret"], headers["webhook-id"], headers["webhook-timestamp"], vector["body"]), vector["name"]
      problem = Link::Signature.problem(secret: vector["secret"], id: headers["webhook-id"], timestamp: headers["webhook-timestamp"],
        signature: headers["webhook-signature"], body: vector["body"], now: Time.at(vector["now"]))
      vector["expect"]["reason"] ? assert_equal(vector["expect"]["reason"], problem, vector["name"]) : assert_nil(problem, vector["name"])
      assert_equal vector["expect"]["valid"], problem.nil?, vector["name"]
      if vector["body_schema"]
        assert Link::Schema.valid?(vector["body_schema"], JSON.parse(vector["body"])), "#{vector["name"]} body fits its schema"
      end
    end
  end

  test "a signature made by Cairn verifies, and its headers are Standard Webhooks'" do
    secret = Link::Credentials.new_signing_secret
    assert_match(/\Awhsec_[A-Za-z0-9+\/]{43}=\z/, secret)
    headers = Link::Signature.headers(secret, "evt_0123456789", "{\"a\":1}", now: Time.at(1_798_479_000))
    assert_equal %w[ webhook-id webhook-timestamp webhook-signature ], headers.keys
    assert_nil Link::Signature.problem(secret: secret, id: "evt_0123456789", timestamp: headers["webhook-timestamp"],
      signature: headers["webhook-signature"], body: "{\"a\":1}", now: Time.at(1_798_479_100))
  end

  test "credentials have the protocol's shapes and are kept as digests or encrypted" do
    assert_match Link::Credentials::TOKEN, Link::Credentials.new_token
    assert_match Link::Credentials::CODE, Link::Credentials.new_code
    sealed = Link::Credentials.encrypt("whsec_secret")
    assert_not_includes sealed, "whsec_secret"
    assert_equal "whsec_secret", Link::Credentials.decrypt(sealed)
    assert_nil Link::Credentials.decrypt("tampered")
  end
end
