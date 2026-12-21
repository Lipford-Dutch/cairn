require "test_helper"

# The owner's Connected apps screen and the linked-deal chip on a project's
# header (Link v1 SPEC §2, §6, §11.3): owner only, silent about other apps
# until one is connected, and never showing a CRM's records to a client.
class ConnectedAppsControllerTest < ActionDispatch::IntegrationTest
  SIBLINGS = /rapport|datum|penciled|onq|lipford/i

  test "only the owner sees it, and empty it names no other app" do
    sign_in_as members(:person)
    get connected_apps_path
    assert_response :forbidden
    post pairing_code_connected_apps_path, params: { scopes: Link::SCOPES }
    assert_response :forbidden
    assert_equal 0, Link::PairingCode.count

    sign_in_as members(:owner)
    get connected_apps_path
    assert_response :success
    assert_select "#link-empty", text: "Connect another app by its address."
    assert_no_match SIBLINGS, response.body
  end

  test "an install with no connections shows nothing of Link anywhere" do
    sign_in_as members(:owner)
    [ projects_path, project_path(projects(:alpha)), admin_path ].each do |path|
      get path
      assert_response :success
      assert_no_match SIBLINGS, response.body, path
      assert_select ".linked-records", count: 0
    end
  end

  test "a pairing code is shown once, with this install's address" do
    sign_in_as members(:owner)
    post pairing_code_connected_apps_path, params: { scopes: %w[ previews:read projects:write ], allow_private: "1" }
    assert_redirected_to connected_apps_path
    follow_redirect!
    code = css_select("#link-pairing-code .link-code__value").text
    assert_match Link::Credentials::CODE, code
    pairing = Link::PairingCode.sole
    assert_equal Link::Credentials.digest(code), pairing.code_digest
    assert_equal [ %w[ previews:read projects:write ], true ], [ pairing.scopes, pairing.allow_private ]
    assert_in_delta 10.minutes.from_now, pairing.expires_at, 5.seconds

    get connected_apps_path
    assert_select "#link-pairing-code", count: 0
    assert_not_includes response.body, code
  end

  test "the owner pauses, forgets locally and removes a connection" do
    connection, = link_connection
    sign_in_as members(:owner)
    get connected_apps_path
    assert_select "##{ActionView::RecordIdentifier.dom_id(connection)}", text: /Rapport/

    post pause_connected_app_path(connection)
    assert_equal [ "paused", "owner" ], connection.reload.values_at(:status, :status_reason)

    connection.update!(status_reason: "restore")
    get connected_apps_path
    assert_match(/Paused because a backup was restored/, response.body)
    assert_select "form[action='#{forget_connected_app_path(connection)}']"

    post forget_connected_app_path(connection)
    assert connection.reload.revoked?
    assert_no_enqueued_jobs(only: Link::DisconnectJob)
    sent = Event.record(:created, item: cards(:frame_walls), by: members(:owner))
    sent.update!(link_connection: connection)
    delete connected_app_path(connection)
    assert_not Link::Connection.exists?(connection.id)
    assert_nil sent.reload.via, "the activity line stays, naming no app"
  end

  test "connecting to an app that cannot be reached says why" do
    sign_in_as members(:owner)
    post connect_connected_apps_path, params: { peer_origin: "https://crm.example.com/deals", code: "ldpair_wv3h2if5n4TD4XLS2Rf9oJ" }
    assert_redirected_to connected_apps_path
    assert_match(/https:\/\/host/, flash[:alert])
  end

  test "the project header shows a linked deal to the team, never to a client, and never its value" do
    connection, = link_connection
    link = link_deal(connection, projects(:alpha))
    link.update!(subtitle: "Acme Corp", status: "Won", preview_fetched_at: 2.minutes.ago)

    sign_in_as members(:person)
    get project_path(projects(:alpha))
    assert_select ".linked-record", text: /Website rebuild.*Acme Corp.*Won.*as of 2 minutes ago/m
    get project_linked_records_path(projects(:alpha))
    assert_response :success
    assert_select ".linked-record", count: 1

    quinn = members(:other)
    projects(:alpha).memberships.create!(member: quinn, role: "client")
    sign_in_as quinn
    get project_path(projects(:alpha))
    assert_response :success
    assert_select ".linked-records", count: 0
    assert_no_match(/Website rebuild|Acme Corp|crm\.example\.com/, response.body)
    get project_linked_records_path(projects(:alpha))
    assert_response :not_found
  end

  test "the chip refreshes a stale preview lazily from the peer, and keeps the last one when it cannot" do
    connection, = link_connection
    link = link_deal(connection, projects(:alpha), title: "Old")
    preview = { protocol: "link/v1", cache_seconds: 300, previews: [ { ref: { url: link.remote_url },
      preview: { type: "deal", id: "42", url: link.remote_url, title: "Website rebuild", status: "Won", subtitle: "Acme Corp", updated_at: "2026-12-19T15:00:00Z" } } ] }
    sign_in_as members(:person)
    with_fake_peer(->(_sent) { [ 200, preview ] }) do |requests|
      get project_linked_records_path(projects(:alpha))
      assert_equal [ "/api/link/v1/previews", 3 ], requests.sole.values_at(:path, :timeout)
    end
    assert_equal [ "Website rebuild", "Acme Corp", "Won" ], link.reload.values_at(:title, :subtitle, :status)

    link.update!(preview_fetched_at: 1.hour.ago)
    with_fake_peer(->(_sent) { raise Link::Client::Failed, "timed out" }) do
      get project_linked_records_path(projects(:alpha))
    end
    assert_response :success
    assert_select ".linked-record", text: /Website rebuild.*as of about 1 hour ago/m
  end
end
