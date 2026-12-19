# Link v1 in tests: a connection made directly, as pairing would leave it,
# with its plaintext credentials; fixture files from link-protocol; and a
# fake peer that answers Link::Client's requests without a network.
module LinkTestHelper
  LINK_FIXTURES = Rails.root.join("test/fixtures/files/link_v1")
  RAPPORT_INSTANCE = "inst_01JF8Z9A8B7C6D5E4F3G2H1J0K".freeze
  TECHAT_INSTANCE = "inst_01JF8Z7T6U5V4W3X2Y1Z0A9B8C".freeze
  TECHAT_ORIGIN = "https://chat.example.com".freeze
  TECHAT_SCOPES = %w[ previews:read events:read events:write items:write ].freeze
  CAIRN_ORIGIN = "https://cairn.example.com".freeze

  def link_fixture(path)
    JSON.parse(LINK_FIXTURES.join(path).read)
  end

  # A connection to a Rapport at https://crm.example.com. Returns
  # [ connection, the token it presents here, the secret it signs with here ].
  def link_connection(status: "active", scopes: Link::SCOPES, granted_by_peer: %w[ previews:read events:read events:write ], **attributes)
    token, secret = Link::Credentials.new_token, Link::Credentials.new_signing_secret
    connection = Link::Connection.create!({ role: "issuer", created_by: members(:owner), local_origin: CAIRN_ORIGIN,
      peer_app: "rapport", peer_version: "0.3.0", peer_instance_id: RAPPORT_INSTANCE, peer_origin: "https://crm.example.com",
      peer_receives_push: true, status: status, paused_at: (Time.current if status == "paused"),
      status_reason: ({ "paused" => "owner", "revoked" => "owner" }[status]), revoked_at: (Time.current if status == "revoked"),
      scopes_granted_to_peer: scopes, scopes_granted_by_peer: granted_by_peer,
      incoming_token_digest: Link::Credentials.digest(token), incoming_signing_secret_ciphertext: Link::Credentials.encrypt(secret),
      outgoing_token_ciphertext: Link::Credentials.encrypt(Link::Credentials.new_token),
      outgoing_signing_secret_ciphertext: Link::Credentials.encrypt(Link::Credentials.new_signing_secret) }.merge(attributes))
    [ connection, token, secret ]
  end

  # A connection to a Techat at https://chat.example.com, with the scopes of
  # the cairn <-> techat profile (SPEC §12.1).
  def techat_connection(**attributes)
    link_connection(peer_app: "techat", peer_version: "0.9.0", peer_instance_id: TECHAT_INSTANCE, peer_origin: TECHAT_ORIGIN,
      scopes: TECHAT_SCOPES, **attributes)
  end

  def link_room(connection, project, id: "14", title: "Website rebuild")
    connection.external_links.create!(project: project, remote_app: "techat", remote_type: "room", remote_id: id,
      remote_url: "#{TECHAT_ORIGIN}/rooms/#{id}", title: title)
  end

  # Techat's answer to a previews request for one room (or other record) by URL.
  def techat_room_preview(url, type: "room", id: "14", title: "Website rebuild")
    { protocol: "link/v1", cache_seconds: 300, previews: [ { ref: { url: url },
      preview: { type: type, id: id, url: url, title: title, status: "Active", subtitle: "Team room", updated_at: "2026-12-28T17:40:00Z" } } ] }
  end

  def link_deal(connection, project, id: "42", title: "Website rebuild")
    connection.external_links.create!(project: project, remote_app: "rapport", remote_type: "deal", remote_id: id,
      remote_url: "https://crm.example.com/deals/#{id}", title: title)
  end

  def link_bearer(token)
    { "Authorization" => "Bearer #{token}", "Content-Type" => "application/json" }
  end

  # Replaces Link::Client#request for the block: each request is passed to
  # the block given here (method, base, path, body, headers) and answered
  # with its [ status, body-as-object, headers ].
  def with_fake_peer(answer)
    requests = []
    original = Link::Client.instance_method(:request)
    Link::Client.define_method(:request) do |request, timeout:|
      sent = { method: request.method, base: @base, path: request.path, body: request.body, token: @token,
        headers: request.each_header.to_h, allow_private: @allow_private, timeout: timeout }
      requests << sent
      status, body, headers = answer.call(sent)
      Link::Client::Response.new(status: status, body: body.is_a?(String) ? body : body.to_json, headers: headers || {})
    end
    yield requests
  ensure
    Link::Client.define_method(:request, original)
    Link::Client.send(:private, :request)
  end
end
