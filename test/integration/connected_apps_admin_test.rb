require "test_helper"

# The owner's Connected apps screen and /admin after the 2026-12-21 review:
# a connection whose keys no longer decrypt says to pair again, its
# permissions change after pairing, a restored copy offers no Disconnect,
# and what a restore paused is listed on /admin to resume at once.
class ConnectedAppsAdminTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as members(:owner)
  end

  # Its keys as another install, with another SECRET_KEY_BASE, locked them.
  def locked_elsewhere(connection)
    other = ActiveSupport::MessageEncryptor.new(SecureRandom.random_bytes(ActiveSupport::MessageEncryptor.key_len))
    connection.update_columns(%w[ incoming_signing_secret outgoing_token outgoing_signing_secret ]
      .to_h { |name| [ "#{name}_ciphertext", other.encrypt_and_sign(Link::Credentials.new_signing_secret) ] })
  end

  test "a connection whose stored keys cannot be read says to pair again" do
    connection, = link_connection
    get connected_apps_path
    assert_select "##{ActionView::RecordIdentifier.dom_id(connection, :unreadable)}", count: 0

    locked_elsewhere(connection)
    assert connection.reload.credentials_unreadable?
    assert_not connection.pushes?
    get connected_apps_path
    assert_select "##{ActionView::RecordIdentifier.dom_id(connection, :unreadable)}", text: /Pair again/
    assert_select "##{ActionView::RecordIdentifier.dom_id(connection, :unreadable)} code", text: "SECRET_KEY_BASE"
  end

  test "pairing ticks nothing by default, and a preset ticks what that kind of app needs" do
    get connected_apps_path
    assert_select "input[name='scopes[]'][checked]", count: 0
    assert_select "a", text: "A CRM"
    assert_select "a", text: "A team chat"

    get connected_apps_path(preset: "chat", form: "pair")
    assert_select "#link-pair[open]"
    assert_equal %w[ previews:read events:read events:write items:write ],
      css_select("#link-pair input[name='scopes[]'][checked]").map { |box| box["value"] }
    assert_select "#link-connect input[name='scopes[]'][checked]", count: 0

    get connected_apps_path(preset: "crm", form: "connect")
    assert_equal %w[ previews:read events:read events:write projects:write ],
      css_select("#link-connect input[name='scopes[]'][checked]").map { |box| box["value"] }
  end

  test "the owner changes a connection's permissions and templates after pairing; nobody else can" do
    connection, = link_connection
    template = projects(:beta).tap { |project| project.update!(template: true) }
    get edit_connected_app_path(connection)
    assert_response :ok
    assert_select "input[name='scopes[]'][checked]", count: Link::SCOPES.size

    patch connected_app_path(connection), params: { scopes: %w[ previews:read bogus:scope ], template_ids: [ template.id ] }
    assert_redirected_to connected_apps_path
    assert_equal [ %w[ previews:read ], [ template.id ] ], connection.reload.values_at(:scopes_granted_to_peer, :allowed_template_ids)
    assert_equal %w[ previews:read ], connection.document[:scopes][:granted_to_peer], "the other app reads the change from GET /connection"

    sign_in_as members(:person)
    patch connected_app_path(connection), params: { scopes: Link::SCOPES }
    assert_response :forbidden
    assert_equal %w[ previews:read ], connection.reload.scopes_granted_to_peer

    connection.forget_locally!(by: members(:owner))
    sign_in_as members(:owner)
    get edit_connected_app_path(connection)
    assert_response :not_found
  end

  test "on a restored copy Disconnect is not offered beside Forget locally" do
    connection, = link_connection
    Link::Connection.active.update_all(status: "paused", status_reason: "restore", paused_at: Time.current)
    get connected_apps_path
    within_connection = "##{ActionView::RecordIdentifier.dom_id(connection)}"
    assert_select "#{within_connection} .link-status", text: "Paused by a restore"
    assert_select "#{within_connection} form[action=?]", forget_connected_app_path(connection)
    assert_select "#{within_connection} form[action=?]", disconnect_connected_app_path(connection), count: 0

    connection.update!(status_reason: "owner")
    get connected_apps_path
    assert_select "#{within_connection} form[action=?]", disconnect_connected_app_path(connection)
  end

  test "a restore leaves a connection paused on purpose as it was, so Resume all never resumes it" do
    by_owner, = link_connection(status: "paused")
    failing, = techat_connection(status: "paused", status_reason: "delivery_failures")
    live, = link_connection(peer_instance_id: "inst_01JF8Z9A8B7C6D5E4F3G2H1J00")
    assert_equal 1, Link::Connection.active.update_all(status: "paused", status_reason: "restore", paused_at: Time.current)
    assert_equal [ "owner", "delivery_failures", "restore" ], [ by_owner, failing, live ].map { |connection| connection.reload.status_reason }
    assert_equal [ live ], Link::RestorePauses.connections.to_a
  end

  test "what a restore paused is listed on /admin and resumed all at once" do
    connection, = link_connection
    project = projects(:alpha)
    webhook, = Webhook.add(project: project, by: members(:owner), url: "https://hooks.example.com/cairn", events: [ "card.created" ])
    owner_paused, = Webhook.add(project: project, by: members(:owner), url: "https://hooks.example.com/other", events: [ "card.created" ])
    owner_paused.update!(active: false)
    Link::Connection.active.update_all(status: "paused", status_reason: "restore", paused_at: Time.current)
    webhook.update_columns(active: false, paused_by_restore_at: Time.current)

    get admin_path
    assert_select "#restore-pauses li", count: 2
    assert_select "#restore-pauses", text: /hooks\.example\.com\/cairn/
    assert_select "#restore-pauses", text: /hooks\.example\.com\/other/, count: 0

    get project_webhooks_path(project)
    assert_select "##{ActionView::RecordIdentifier.dom_id(webhook)} .webhook-status", text: /Paused by a restore/
    assert_select "##{ActionView::RecordIdentifier.dom_id(owner_paused)} .webhook-status", text: "Paused"

    sign_in_as members(:person)
    post resume_restored_connected_apps_path
    assert_response :forbidden
    assert_not webhook.reload.active?

    sign_in_as members(:owner)
    document = ->(_sent) { [ 200, connection.document.deep_stringify_keys.merge("local" => { "app" => "rapport", "version" => "0.3.0", "instance_id" => connection.peer_instance_id }) ] }
    with_fake_peer(document) { post resume_restored_connected_apps_path }
    assert_redirected_to admin_path
    assert webhook.reload.active?
    assert_nil webhook.paused_by_restore_at
    assert_not owner_paused.reload.active?, "a webhook paused by a person stays paused"
    assert connection.reload.active?
    get admin_path
    assert_select "#restore-pauses", count: 0
  end
end
