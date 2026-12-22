require "test_helper"

# Cairn as the initiator (Link v1 SPEC §5.1): its owner pastes another app's
# address and code; Cairn reads discovery through the address guard, sends
# its own credentials and stores the issuer's.
class Link::PairingTest < ActiveSupport::TestCase
  ORIGIN = "https://crm.example.com".freeze

  def rapport(requests_seen = nil)
    lambda do |sent|
      case [ sent[:method], sent[:path] ]
      when [ "GET", "/.well-known/lipford-dutch.json" ]
        [ 200, link_fixture("valid/discovery/rapport-minimal.json").merge("app" => "rapport") ]
      when [ "POST", "/api/link/v1/pair" ]
        requests_seen << JSON.parse(sent[:body]) if requests_seen
        reply = link_fixture("valid/pair-response/cairn-issuer.json")
        reply["peer"] = { "app" => "rapport", "version" => "0.3.0", "instance_id" => RAPPORT_INSTANCE, "origin" => ORIGIN, "receives_push" => true }
        reply["scopes"] = %w[ previews:read events:read events:write ]
        [ 201, reply ]
      when [ "GET", "/api/link/v1/connection" ]
        [ 200, { "status" => "active" } ]
      end
    end
  end

  test "pairs with an app by its address and code" do
    sent = []
    connection = with_fake_peer(rapport(sent)) do |requests|
      Link::Pairing.new(origin: CAIRN_ORIGIN).connect!(by: members(:owner), peer_origin: "https://CRM.example.com/",
        code: "ldpair_wv3h2if5n4TD4XLS2Rf9oJ", scopes: %w[ previews:read events:read events:write projects:write bogus ]).tap do
        assert_equal [ "/.well-known/lipford-dutch.json", "/api/link/v1/pair", "/api/link/v1/connection" ], requests.map { |request| request[:path] }
        assert requests.none? { |request| request[:allow_private] }
      end
    end
    request = sent.sole
    assert Link::Schema.valid?("pair-request", request), request.to_json
    assert_equal CAIRN_ORIGIN, request.dig("peer", "origin")
    assert_equal %w[ previews:read events:read events:write projects:write ], request["scopes"], "only scopes Cairn knows, as chosen"

    assert_equal [ "initiator", "rapport", ORIGIN, "active" ], connection.values_at(:role, :peer_app, :peer_origin, :status)
    assert_equal Link::Credentials.digest(request.dig("credentials", "token")), connection.incoming_token_digest
    assert_equal request.dig("credentials", "signing_secret"), connection.incoming_signing_secret
    assert_equal link_fixture("valid/pair-response/cairn-issuer.json").dig("credentials", "token"), connection.outgoing_token
    assert_nil connection.last_error
  end

  test "refuses addresses that are not origins, or private ones not allowed, before calling anything" do
    pairing = Link::Pairing.new(origin: CAIRN_ORIGIN)
    with_fake_peer(->(_sent) { flunk "nothing is called" }) do
      [ "https://crm.example.com/deals", "http://crm.example.com", "https://user@crm.example.com", "ftp://crm.example.com" ].each do |origin|
        assert_raises(Link::Pairing::Failed, origin) { pairing.connect!(by: members(:owner), peer_origin: origin, code: "ldpair_wv3h2if5n4TD4XLS2Rf9oJ", scopes: []) }
      end
      error = assert_raises(Link::Pairing::Failed) { pairing.connect!(by: members(:owner), peer_origin: "http://localhost:3001", code: "ldpair_wv3h2if5n4TD4XLS2Rf9oJ", scopes: []) }
      assert_match(/private network/, error.message)
      assert_raises(NotAllowed) { pairing.connect!(by: members(:person), peer_origin: ORIGIN, code: "ldpair_wv3h2if5n4TD4XLS2Rf9oJ", scopes: []) }
    end
  end

  test "when one address of an app cannot be reached the next is tried" do
    server = TCPServer.new("127.0.0.1", 0)
    thread = Thread.new do
      client = server.accept
      while (line = client.gets) && line != "\r\n"; end
      client.write("HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\n{}")
      client.close
    end
    original = Resolv.method(:getaddresses)
    Resolv.define_singleton_method(:getaddresses) { |_host| [ "::1", "127.0.0.1" ] }
    assert_equal 200, Link::Client.new("http://crm.example.com:#{server.addr[1]}", allow_private: true).get("/").status
  ensure
    Resolv.define_singleton_method(:getaddresses, original) if original
    server&.close
    thread&.kill
  end

  test "the address guard refuses private and metadata addresses unless allowed per connection" do
    assert_raises(Link::Address::Refused) { Link::Address.resolve!("127.0.0.1", allow_private: false) }
    assert_raises(Link::Address::Refused) { Link::Address.resolve!("100.101.102.103", allow_private: false) }
    assert_equal [ "100.101.102.103" ], Link::Address.resolve!("100.101.102.103", allow_private: true)
    assert_raises(Link::Address::Refused) { Link::Address.resolve!("169.254.169.254", allow_private: true) }
    ENV["CAIRN_ALLOW_LOCAL_WEBHOOKS"] = "1"
    assert_raises(Link::Address::Refused, "the install-wide webhook override does not apply") { Link::Address.resolve!("127.0.0.1", allow_private: false) }
  ensure
    ENV.delete("CAIRN_ALLOW_LOCAL_WEBHOOKS")
  end

  test "an app that does not speak Link v1, or refuses the code, leaves no connection" do
    not_link = ->(_sent) { [ 200, { "name" => "Something else" } ] }
    with_fake_peer(not_link) do
      error = assert_raises(Link::Pairing::Failed) { Link::Pairing.new(origin: CAIRN_ORIGIN).connect!(by: members(:owner), peer_origin: ORIGIN, code: "ldpair_wv3h2if5n4TD4XLS2Rf9oJ", scopes: []) }
      assert_match(/No Link v1 app/, error.message)
    end
    refusing = ->(sent) { sent[:path] == "/api/link/v1/pair" ? [ 400, { error: { code: "pairing_code_invalid", message: "No." } } ] : rapport.call(sent) }
    with_fake_peer(refusing) do
      error = assert_raises(Link::Pairing::Failed) { Link::Pairing.new(origin: CAIRN_ORIGIN).connect!(by: members(:owner), peer_origin: ORIGIN, code: "ldpair_wv3h2if5n4TD4XLS2Rf9oJ", scopes: []) }
      assert_match(/not accepted/, error.message)
    end
    assert_equal 0, Link::Connection.count
  end
end
