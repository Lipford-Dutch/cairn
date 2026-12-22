require "test_helper"

# Link v1's endpoints (SPEC §4 to §8, §11.2), as a paired Rapport would call
# them, with every answer checked against the protocol's schemas.
class LinkV1Test < ActionDispatch::IntegrationTest
  setup do
    https!
    host! "cairn.example.com"
  end

  def assert_link_error(code, status)
    assert_response status
    assert_equal code, response.parsed_body.dig("error", "code")
    assert Link::Schema.valid?("error", response.parsed_body), response.body
  end

  def pair_request(code, instance_id: RAPPORT_INSTANCE, **peer)
    link_fixture("valid/pair-request/rapport-to-cairn.json").tap do |body|
      body["code"] = code
      body["peer"]["instance_id"] = instance_id
      body["peer"].delete("server_origin")
      body["peer"].merge!(peer.stringify_keys)
    end
  end

  def post_json(path, body, headers = {})
    post path, params: body.is_a?(String) ? body : body.to_json, headers: { "Content-Type" => "application/json" }.merge(headers)
  end

  # --- Discovery ---

  test "discovery is public, fits its schema and says nothing of who or what is here" do
    get "/.well-known/lipford-dutch.json"
    assert_response :ok
    document = response.parsed_body
    assert Link::Schema.valid?("discovery", document), response.body
    assert_equal({ "protocol" => "link/v1", "app" => "cairn", "version" => Cairn::VERSION }, document.slice("protocol", "app", "version"))
    assert_equal "/api/link/v1", document.dig("endpoints", "link")
    assert_equal %w[ app endpoints instance_id protocol version ], document.keys.sort
    names = Member.pluck(:name) + Member.pluck(:email_address).compact + Project.pluck(:name)
    assert_empty names.select { |name| response.body.include?(name) }
    assert_nil response.headers["Set-Cookie"]

    get "/.well-known/lipford-dutch.json"
    assert_equal document["instance_id"], response.parsed_body["instance_id"], "the install id is made once"
  end

  # --- Pairing ---

  test "pairing spends a code once and answers with Cairn's own credentials" do
    _code, plaintext = Link::PairingCode.mint!(by: members(:owner), scopes: Link::SCOPES, template_ids: [])
    post_json "/api/link/v1/pair", pair_request(plaintext)
    assert_response :created
    reply = response.parsed_body
    assert Link::Schema.valid?("pair-response", reply), response.body
    assert_equal "https://cairn.example.com", reply.dig("peer", "origin")
    assert_equal Link::SCOPES, reply["scopes"]

    connection = Link::Connection.find_by!(public_id: reply["connection_id"])
    assert connection.active?
    assert_equal "https://crm.example.com", connection.peer_origin
    assert_equal Link::Credentials.digest(reply.dig("credentials", "token")), connection.incoming_token_digest
    assert_equal reply.dig("credentials", "signing_secret"), connection.incoming_signing_secret
    sent = link_fixture("valid/pair-request/rapport-to-cairn.json")["credentials"]
    assert_equal sent["token"], connection.outgoing_token
    assert_equal sent["signing_secret"], connection.outgoing_signing_secret
    assert_not_includes Link::Connection.connection.select_all("SELECT * FROM link_connections").to_a.to_s, reply.dig("credentials", "token")

    get "/api/link/v1/connection", headers: link_bearer(reply.dig("credentials", "token"))
    assert_response :ok
    assert Link::Schema.valid?("connection", response.parsed_body), response.body
    assert_equal "active", response.parsed_body["status"]

    post_json "/api/link/v1/pair", pair_request(plaintext, instance_id: "inst_01JF8Z9A8B7C6D5E4F3G2H1ZZZ")
    assert_link_error "pairing_code_invalid", :bad_request
  end

  test "of two pair requests holding the same usable code, only one gets a connection" do
    _code, plaintext = Link::PairingCode.mint!(by: members(:owner), scopes: [])
    original = Link::PairingCode.method(:find_usable)
    # The other request spends it after this one has looked it up.
    Link::PairingCode.define_singleton_method(:find_usable) do |text|
      original.call(text).tap { |code| Link::PairingCode.where(id: code.id).update_all(used_at: Time.current) }
    end
    assert_no_difference -> { Link::Connection.count } do
      post_json "/api/link/v1/pair", pair_request(plaintext)
    end
    assert_link_error "pairing_code_invalid", :bad_request
  ensure
    Link::PairingCode.define_singleton_method(:find_usable, original) if original
  end

  test "every problem with the code answers the same, so the endpoint is no oracle" do
    _expired, expired = Link::PairingCode.mint!(by: members(:owner), scopes: [])
    Link::PairingCode.last.update!(expires_at: 1.minute.ago)
    _voided, voided = Link::PairingCode.mint!(by: members(:owner), scopes: [])
    Link::PairingCode.last.update!(failed_attempts: Link::PairingCode::MAX_FAILURES)
    answers = [ "ldpair_unknownunknownunknown1", expired, voided ].map do |code|
      post_json "/api/link/v1/pair", pair_request(code)
      assert_link_error "pairing_code_invalid", :bad_request
      response.body
    end
    assert_equal 1, answers.uniq.size
    assert_equal 0, Link::Connection.count
  end

  test "an install cannot pair with itself, twice with the same app, or at a private address it was not allowed" do
    code, plaintext = Link::PairingCode.mint!(by: members(:owner), scopes: [])
    post_json "/api/link/v1/pair", pair_request(plaintext, instance_id: Link::Identity.instance_id)
    assert_link_error "invalid_request", :bad_request

    post_json "/api/link/v1/pair", pair_request(plaintext, origin: "http://localhost:3001")
    assert_link_error "address_not_allowed", :forbidden
    post_json "/api/link/v1/pair", pair_request(plaintext, server_origin: "http://100.101.102.103:3001")
    assert_link_error "address_not_allowed", :forbidden
    assert_equal 3, code.reload.failed_attempts

    link_connection
    post_json "/api/link/v1/pair", pair_request(plaintext)
    assert_link_error "invalid_request", :bad_request
    assert_equal 4, code.reload.failed_attempts
    assert_nil code.used_at, "a refused attempt does not spend the code"
  end

  test "a private server address is accepted when the owner allowed it" do
    _code, plaintext = Link::PairingCode.mint!(by: members(:owner), scopes: %w[ previews:read ], allow_private: "1")
    post_json "/api/link/v1/pair", pair_request(plaintext, server_origin: "http://100.101.102.103:3001")
    assert_response :created
    connection = Link::Connection.last
    assert connection.allow_private
    assert_equal "http://100.101.102.103:3001", connection.server_base
  end

  test "a malformed or wrong-protocol pair request is refused before the code is looked at" do
    post_json "/api/link/v1/pair", "not json"
    assert_link_error "invalid_request", :bad_request
    post_json "/api/link/v1/pair", pair_request("ldpair_wv3h2if5n4TD4XLS2Rf9oJ").merge("protocol" => "link/v2")
    assert_link_error "protocol_unsupported", :bad_request
    post_json "/api/link/v1/pair", pair_request("ldpair_wv3h2if5n4TD4XLS2Rf9oJ").merge("extra" => true)
    assert_link_error "invalid_request", :bad_request
  end

  test "pairing is rate limited per address" do
    10.times { post_json "/api/link/v1/pair", pair_request("ldpair_unknownunknownunknown1") }
    post_json "/api/link/v1/pair", pair_request("ldpair_unknownunknownunknown1")
    assert_link_error "rate_limited", :too_many_requests
    assert_equal "60", response.headers["Retry-After"]
  end

  # --- Connection lifecycle ---

  test "a missing, unknown or other kind of token is unauthorized" do
    get "/api/link/v1/connection"
    assert_link_error "unauthorized", :unauthorized
    get "/api/link/v1/connection", headers: link_bearer("ldlink_" + "x" * 44)
    assert_link_error "unauthorized", :unauthorized
    get "/api/link/v1/connection", headers: bearer(agent_token_on(projects(:alpha)))
    assert_link_error "unauthorized", :unauthorized
  end

  test "a connection token is not an agent's: it opens nothing else" do
    _connection, token = link_connection
    get "/api/projects", headers: link_bearer(token)
    assert_response :unauthorized
    post "/mcp", params: { jsonrpc: "2.0", id: 1, method: "tools/list" }.to_json, headers: link_bearer(token)
    assert_response :unauthorized
  end

  test "while paused only the connection itself answers; DELETE revokes, idempotently" do
    connection, token = link_connection(status: "paused")
    get "/api/link/v1/connection", headers: link_bearer(token)
    assert_response :ok
    assert_equal "owner", response.parsed_body["status_reason"]
    assert Link::Schema.valid?("connection", response.parsed_body)
    get "/api/link/v1/events", headers: link_bearer(token)
    assert_link_error "connection_paused", :locked

    2.times do
      delete "/api/link/v1/connection", headers: link_bearer(token)
      assert_response :ok
      assert_equal %w[ revoked peer_revoked ], response.parsed_body.values_at("status", "status_reason")
      assert Link::Schema.valid?("connection", response.parsed_body), response.body
    end
    assert_nil connection.reload.outgoing_token, "its credentials are destroyed"
    assert_nil connection.incoming_signing_secret
    get "/api/link/v1/connection", headers: link_bearer(token)
    assert_link_error "connection_revoked", :unauthorized
    post_json "/api/link/v1/previews", { protocol: "link/v1", refs: [ { type: "project", id: "1" } ] }, link_bearer(token)
    assert_link_error "connection_revoked", :unauthorized
  end

  test "an unknown Link route is not_found in the protocol's shape" do
    get "/api/link/v1/nothing-here"
    assert_link_error "not_found", :not_found
  end

  # --- Previews ---

  test "previews answer each ref in order, and null alike for what is missing or not linked" do
    connection, token = link_connection
    alpha, beta = projects(:alpha), projects(:beta)
    link_deal(connection, alpha)
    list = todo_lists(:punch)
    card = cards(:frame_walls)
    refs = [ { url: "#{CAIRN_ORIGIN}/projects/#{alpha.id}" }, { type: "project", id: beta.id.to_s }, { type: "todo_list", id: list.id.to_s },
      { type: "project", id: "999999" }, { url: "https://elsewhere.example.com/projects/#{alpha.id}" }, { url: "#{CAIRN_ORIGIN}/projects/#{alpha.id}?x=1" } ]
    refs << { type: "card", id: card.id.to_s }
    post_json "/api/link/v1/previews", { protocol: "link/v1", refs: refs }, link_bearer(token)
    assert_response :ok
    answer = response.parsed_body
    assert Link::Schema.valid?("previews-response", answer), response.body
    assert_equal 300, answer["cache_seconds"]
    previews = answer["previews"].map { |item| item["preview"] }

    assert_equal [ "project", alpha.id.to_s, alpha.name, "Active" ], previews[0].values_at("type", "id", "title", "status")
    assert_equal "#{CAIRN_ORIGIN}/projects/#{alpha.id}", previews[0]["url"]
    assert_operator previews[0]["progress"]["done"], :<=, previews[0]["progress"]["total"]
    assert_nil previews[1], "an unlinked project is null"
    assert_equal [ list.id.to_s, list.name ], previews[2].values_at("id", "title")
    assert_equal [ nil, nil, nil ], previews[3..5]
    assert_equal [ card.id.to_s, card.title, "#{CAIRN_ORIGIN}/projects/#{alpha.id}/cards/#{card.id}" ], previews[6].values_at("id", "title", "url")
    assert_equal refs.map(&:stringify_keys), answer["previews"].map { |item| item["ref"] }
    assert_no_match(/@|<p>/, response.body)
  end

  test "previews need previews:read and a valid request" do
    _connection, token = link_connection(scopes: %w[ events:read ])
    post_json "/api/link/v1/previews", { protocol: "link/v1", refs: [ { type: "project", id: "1" } ] }, link_bearer(token)
    assert_link_error "scope_missing", :forbidden

    _other, token = link_connection(peer_instance_id: "inst_01JF8Z9A8B7C6D5E4F3G2H1J00")
    post_json "/api/link/v1/previews", { protocol: "link/v1", refs: Array.new(26) { { type: "project", id: "1" } } }, link_bearer(token)
    assert_link_error "invalid_request", :bad_request
  end

  # --- Events in ---

  def push(token, secret, envelope, id: envelope["id"], timestamp: Time.current.to_i, body: envelope.to_json, signature: nil)
    signature ||= Link::Signature.sign(secret, id, timestamp, body)
    post "/api/link/v1/events", params: body, headers: link_bearer(token).merge(
      "webhook-id" => id, "webhook-timestamp" => timestamp.to_s, "webhook-signature" => signature)
  end

  def deal_won(project)
    link_fixture("valid/rapport-cairn-events/rapport-deal-won.json").tap do |event|
      event["id"] = "evt_" + SecureRandom.alphanumeric(26)
      event["links"] = [ { "app" => "cairn", "type" => "project", "id" => project.id.to_s, "url" => "#{CAIRN_ORIGIN}/projects/#{project.id}" } ]
    end
  end

  test "an event whose own work hits a unique index is not taken for one seen before" do
    connection, token, secret = link_connection
    link = link_deal(connection, projects(:alpha), title: "Old title")
    event = deal_won(projects(:alpha))
    apply = Link::Inbound.instance_method(:apply)
    Link::Inbound.define_method(:apply) { |_envelope| raise ActiveRecord::RecordNotUnique, "another index" }
    begin
      assert_raises(ActiveRecord::RecordNotUnique) { push(token, secret, event) }
    ensure
      Link::Inbound.define_method(:apply, apply)
    end
    push(token, secret, event)
    assert_response :no_content
    assert_equal "Website rebuild", link.reload.title
  end

  test "a signed event is accepted once, refreshing the linked deal's chip; value is never kept" do
    connection, token, secret = link_connection
    link = link_deal(connection, projects(:alpha), title: "Old title")
    event = deal_won(projects(:alpha))
    event["data"]["value"] = { "amount" => "12000.00", "currency" => "USD" }
    push(token, secret, event)
    assert_response :no_content
    assert_equal [ "Website rebuild", "Acme Corp", "Won" ], link.reload.values_at(:title, :subtitle, :status)
    assert_not_includes Link::ExternalLink.where(id: link.id).to_a.to_json, "12000"

    link.update!(status: "Changed here")
    push(token, secret, event)
    assert_response :no_content
    assert_equal "Changed here", link.reload.status, "a delivery seen before is ignored"
    assert_equal 1, connection.received_events.count
  end

  test "pushed events are checked in order: window, signature over the raw bytes, schema, id" do
    _connection, token, secret = link_connection
    event = deal_won(projects(:alpha))

    push(token, secret, event, timestamp: 301.seconds.ago.to_i)
    assert_link_error "timestamp_out_of_window", :unauthorized
    push(token, secret, event, timestamp: "2026-12-28T17:30:00Z")
    assert_link_error "timestamp_out_of_window", :unauthorized
    push(token, secret, event, signature: Link::Signature.sign(Link::Credentials.new_signing_secret, event["id"], Time.current.to_i, event.to_json))
    assert_link_error "signature_invalid", :unauthorized
    signed = Link::Signature.sign(secret, event["id"], Time.current.to_i, event.to_json)
    push(token, secret, event, body: JSON.pretty_generate(event), signature: signed)
    assert_link_error "signature_invalid", :unauthorized
    push(token, secret, event.merge("data" => event["data"].merge("notes" => "CRM notes")))
    assert_link_error "invalid_request", :bad_request
    push(token, secret, event, id: "evt_someotherid0000000000")
    assert_link_error "invalid_request", :bad_request
  end

  test "rapport's link.created and link.deleted mirror a link to a Cairn project" do
    connection, token, secret = link_connection
    project = projects(:alpha)
    created = link_fixture("valid/rapport-cairn-events/rapport-link-created.json")
    created["links"] = [ { "app" => "cairn", "type" => "project", "id" => project.id.to_s, "url" => "#{CAIRN_ORIGIN}/projects/#{project.id}" } ]
    push(token, secret, created)
    assert_response :no_content
    link = connection.external_links.sole
    assert_equal [ project, created.dig("subject", "id"), false ], [ link.project, link.remote_id, link.visible_to_clients ]

    deleted = created.merge("id" => "evt_" + SecureRandom.alphanumeric(26), "type" => "link.deleted")
    push(token, secret, deleted)
    assert_response :no_content
    assert_empty connection.external_links
  end

  test "a connection whose signing secret cannot be read accepts no pushed event, even one signed with an empty key" do
    connection, token = link_connection
    other = ActiveSupport::MessageEncryptor.new(SecureRandom.random_bytes(ActiveSupport::MessageEncryptor.key_len))
    connection.update_columns(incoming_signing_secret_ciphertext: other.encrypt_and_sign(Link::Credentials.new_signing_secret))
    assert_nil connection.reload.incoming_signing_secret

    created = link_fixture("valid/rapport-cairn-events/rapport-link-created.json")
    created["links"] = [ { "app" => "cairn", "type" => "project", "id" => projects(:alpha).id.to_s, "url" => "#{CAIRN_ORIGIN}/projects/#{projects(:alpha).id}" } ]
    timestamp = Time.current.to_i
    forged = "v1," + Base64.strict_encode64(OpenSSL::HMAC.digest("SHA256", "", "#{created["id"]}.#{timestamp}.#{created.to_json}"))
    push(token, nil, created, timestamp: timestamp, signature: forged)
    assert_link_error "signature_invalid", :unauthorized
    assert_empty connection.external_links

    assert_equal "signature_invalid", Link::Signature.problem(secret: "", id: created["id"], timestamp: timestamp, signature: forged, body: created.to_json)
    assert_equal "signature_invalid", Link::Signature.problem(secret: "whsec_", id: created["id"], timestamp: timestamp, signature: forged, body: created.to_json)
    assert_raises(ArgumentError) { Link::Signature.sign("whsec_", created["id"], timestamp, created.to_json) }
  end

  test "an event caused by one of Cairn's own is recorded but not acted on" do
    connection, token, secret = link_connection
    link = link_deal(connection, projects(:alpha), title: "Untouched")
    own = connection.events.create!(event_id: "evt_owncairnevent0000000001", event_type: "project.created", body: "{}", occurred_at: Time.current)
    push(token, secret, deal_won(projects(:alpha)).merge("cause" => own.event_id))
    assert_response :no_content
    assert_equal "Untouched", link.reload.title
  end

  # --- The pull feed ---

  test "the pull feed pages through this connection's events with an opaque cursor" do
    connection, token = link_connection
    link_deal(connection, projects(:alpha))
    other, = link_connection(peer_instance_id: "inst_01JF8Z9A8B7C6D5E4F3G2H1J00")
    3.times { Link::Outbox.project_state(projects(:alpha), "project.archived", members(:person)) }
    assert_empty other.events, "a connection hears only of projects linked to it"

    get "/api/link/v1/events", params: { limit: 2 }, headers: link_bearer(token)
    assert_response :ok
    page = response.parsed_body
    assert Link::Schema.valid?("events-page", page), response.body
    assert page["has_more"]
    assert_equal 2, page["events"].size
    page["events"].each { |event| assert Link::Schema.valid?("rapport-cairn-events", event), event.to_json }

    get "/api/link/v1/events", params: { after: page["next_cursor"] }, headers: link_bearer(token)
    rest = response.parsed_body
    assert_equal 1, rest["events"].size
    assert_not rest["has_more"]
    assert_equal connection.events.order(:id).pluck(:event_id), (page["events"] + rest["events"]).map { |event| event["id"] }

    get "/api/link/v1/events", params: { after: rest["next_cursor"] }, headers: link_bearer(token)
    assert_equal [ [], rest["next_cursor"], false ], response.parsed_body.values_at("events", "next_cursor", "has_more")

    connection.events.first.delete
    get "/api/link/v1/events", params: { after: page["events"].first["id"].then { "e#{Link::Event.minimum(:id).to_i - 1}" } }, headers: link_bearer(token)
    assert_link_error "cursor_expired", :gone
    get "/api/link/v1/events", params: { after: "not a cursor" }, headers: link_bearer(token)
    assert_link_error "invalid_request", :bad_request
  end

  test "an empty feed has no cursor" do
    _connection, token = link_connection
    get "/api/link/v1/events", headers: link_bearer(token)
    assert_equal({ "protocol" => "link/v1", "events" => [], "next_cursor" => nil, "has_more" => false }, response.parsed_body)
    assert Link::Schema.valid?("events-page", response.parsed_body)
  end

  # --- Starting a project from a won deal (rapport <-> cairn) ---

  def start_request(template_id: nil, member_emails: [ members(:person).email_address, "nobody@example.com" ])
    link_fixture("valid/rapport-cairn-project-create-request/from-won-deal-with-template.json")
      .merge("template_id" => template_id, "member_emails" => member_emails)
  end

  def start_headers(token, key = "rapport:deal:#{SecureRandom.hex(4)}:won")
    link_bearer(token).merge("Idempotency-Key" => key)
  end

  test "a deal starts one project: no Idempotency-Key is refused, and a new key for the same deal answers with its project" do
    connection, token = link_connection
    post_json "/api/projects", start_request, link_bearer(token)
    assert_link_error "invalid_request", :bad_request
    assert_match "Idempotency-Key", response.parsed_body.dig("error", "message")

    assert_difference -> { Project.count } => 1, -> { connection.events.count } => 1 do
      post_json "/api/projects", start_request, start_headers(token, "a")
    end
    assert_response :created
    first = response.parsed_body

    assert_no_difference -> { Project.count + connection.external_links.count + connection.events.count } do
      post_json "/api/projects", start_request, start_headers(token, "b")
      assert_response :ok
      post_json "/api/projects", start_request.merge("name" => "Another name"), start_headers(token, "c")
      assert_response :ok
    end
    answer = response.parsed_body
    assert Link::Schema.valid?("rapport-cairn-project-create-response", answer), response.body
    assert_equal [ false, first["project"], [] ], answer.values_at("created", "project", "skipped_member_emails")

    other, other_token = link_connection(peer_instance_id: "inst_01JF8Z9A8B7C6D5E4F3G2H1J00")
    assert_difference -> { Project.count } => 1 do
      post_json "/api/projects", start_request, start_headers(other_token, "a")
    end
    assert_response :created, "another CRM's deal 42 is its own"
    assert_equal 1, other.external_links.count
  end

  test "a deal the CRM linked from its side and Cairn's team has not accepted starts a project of its own" do
    connection, token, secret = link_connection
    created = link_fixture("valid/rapport-cairn-events/rapport-link-created.json")
    created["links"] = [ { "app" => "cairn", "type" => "project", "id" => projects(:alpha).id.to_s, "url" => "#{CAIRN_ORIGIN}/projects/#{projects(:alpha).id}" } ]
    push(token, secret, created)
    deal = start_request["external_ref"].merge("id" => created.dig("subject", "id"))
    post_json "/api/projects", start_request.merge("external_ref" => deal), start_headers(token)
    assert_response :created
    assert_not_equal projects(:alpha).id.to_s, response.parsed_body.dig("project", "id"), "the waiting link is not shown to the CRM"
  end

  test "an Idempotency-Key that is not plain ASCII is refused" do
    _connection, token = link_connection
    post_json "/api/projects", start_request, start_headers(token, "\xC3\xA91".b)
    assert_link_error "invalid_request", :bad_request
  end

  test "an event that could not be applied is not kept, so sending it again works" do
    connection, token, secret = link_connection
    link = link_deal(connection, projects(:alpha), title: "Old title")
    event = deal_won(projects(:alpha))
    original = Link::ReceivedEvent.instance_method(:update!)
    Link::ReceivedEvent.define_method(:update!) { |*| raise "the disk is full" }
    assert_raises(RuntimeError) { push(token, secret, event) }
    Link::ReceivedEvent.define_method(:update!, original)
    assert_equal "Old title", link.reload.title

    push(token, secret, event)
    assert_response :no_content
    assert_equal "Website rebuild", link.reload.title
  ensure
    Link::ReceivedEvent.remove_method(:update!) if Link::ReceivedEvent.method_defined?(:update!, false)
  end

  test "a won deal starts a project once per Idempotency-Key, with the deal as a team-only link" do
    connection, token = link_connection
    template = projects(:alpha).tap { |project| project.update!(template: true) }
    connection.update!(allowed_template_ids: [ template.id ])
    headers = link_bearer(token).merge("Idempotency-Key" => "rapport:deal:42:won")

    assert_difference -> { Project.count } => 1, -> { connection.events.count } => 1 do
      post_json "/api/projects", start_request(template_id: template.id.to_s), headers
    end
    assert_response :created
    answer = response.parsed_body
    assert Link::Schema.valid?("rapport-cairn-project-create-response", answer), response.body
    assert answer["created"]
    assert_equal [ "nobody@example.com" ], answer["skipped_member_emails"]
    project = Project.find(answer.dig("project", "id"))
    assert_equal "#{CAIRN_ORIGIN}/projects/#{project.id}", answer.dig("project", "url")
    assert_includes project.members, members(:person)
    assert_includes project.members, members(:owner)
    link = project.then { |p| Link::ExternalLink.find_by!(project: p) }
    assert_equal [ "deal", "42", false ], [ link.remote_type, link.remote_id, link.visible_to_clients ]
    event = connection.events.last.envelope
    assert_equal "project.created", event["type"]
    assert_equal [ "42" ], event["links"].map { |ref| ref["id"] }
    assert_equal template.name, event.dig("data", "template", "name")
    assert Link::Schema.valid?("rapport-cairn-events", event)

    assert_no_difference -> { Project.count } do
      post_json "/api/projects", start_request(template_id: template.id.to_s), headers
    end
    assert_response :ok
    assert_equal false, response.parsed_body["created"]
    assert_equal answer["project"], response.parsed_body["project"]
    assert Link::Schema.valid?("rapport-cairn-project-create-response", response.parsed_body)

    post_json "/api/projects", start_request(template_id: nil), headers
    assert_link_error "idempotency_conflict", :conflict
  end

  test "starting a project needs projects:write, an allowed template and a closed body" do
    connection, token = link_connection(scopes: %w[ previews:read ])
    post_json "/api/projects", start_request, start_headers(token)
    assert_link_error "scope_missing", :forbidden

    connection.update!(scopes_granted_to_peer: Link::SCOPES)
    post_json "/api/projects", start_request(template_id: projects(:beta).id.to_s), start_headers(token)
    assert_link_error "forbidden", :forbidden
    post_json "/api/projects", start_request.merge("description" => "CRM notes", "value" => "12000"), start_headers(token)
    assert_link_error "invalid_request", :bad_request
    post_json "/api/projects", start_request.merge("trigger" => "import"), start_headers(token)
    assert_link_error "invalid_request", :bad_request
  end

  test "a client account and a removed person are skipped without saying why" do
    _connection, token = link_connection
    client = Member.create!(name: "Cleo Client", email_address: "cleo@example.com", password: "client-pass-1")
    projects(:beta).memberships.create!(member: client, role: "client")
    post_json "/api/projects", start_request(member_emails: [ client.email_address, members(:removed).email_address ]), start_headers(token)
    assert_response :created
    assert_equal [ client.email_address, members(:removed).email_address ], response.parsed_body["skipped_member_emails"]
    assert_not_includes Project.last.members, client
  end

  test "parameter filter redacts Link v1 pairing codes without hiding other code keys" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    filtered = filter.filter(
      "protocol" => "link/v1",
      "code" => "ldpair_test1234567890",
      "status_code" => "200"
    )
    assert_equal "[FILTERED]", filtered["code"]
    assert_equal "200", filtered["status_code"]
  end
end
