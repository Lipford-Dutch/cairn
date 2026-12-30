require "application_system_test_case"

# The owner pairs an app from Admin (Link v1): the screen starts empty and
# names no other app, makes a code shown once, and lists a connection with
# what it may do, to change, pause and forget locally. Nothing is granted
# unless chosen; a preset ticks what a CRM or a chat needs. A connection
# whose keys no longer decrypt says to pair again, and a restored copy never
# offers Disconnect. What a restore paused is resumed from /admin at once.
class ConnectedAppsTest < ApplicationSystemTestCase
  test "the owner makes a pairing code and manages a connection" do
    sign_in members(:owner)
    visit admin_path
    click_on "Connected apps"
    assert_selector "h1", text: "Connected apps"
    assert_text "Connect another app by its address."

    find("#link-pair summary").click
    assert_no_selector "#link-pair input[name='scopes[]']:checked"
    within("#link-pair") { click_on "A team chat" }
    assert_selector "#link-pair[open]"
    assert_checked_field "Add a card or to-do to a linked project when a person there sends one"
    assert_no_checked_field "Start a project when a person there asks"
    uncheck "Add a card or to-do to a linked project when a person there sends one"
    click_on "Make a pairing code"
    assert_text "Pairing code made"
    code = find("#link-pairing-code .link-code__value").text
    assert_match Link::Credentials::CODE, code
    assert_equal %w[ previews:read events:read events:write ], Link::PairingCode.sole.scopes

    connection, = link_connection
    visit connected_apps_path
    assert_no_selector "#link-pairing-code"
    within "##{dom_id(connection)}" do
      assert_text "Rapport"
      assert_text "Active"
      click_on "Change permissions"
    end
    uncheck "Start a project when a person there asks"
    click_on "Save"
    assert_text "Changed what Rapport may do here."
    assert_not connection.reload.granted_to_peer?("projects:write")
    within "##{dom_id(connection)}" do
      assert_no_text "projects:write"
      click_on "Pause"
    end
    assert_text "Paused Rapport."
    within("##{dom_id(connection)}") do
      accept_question("Forget Rapport here without telling it? Use this on a restored copy.") { click_on "Forget locally" }
    end
    assert_text "Forgot Rapport here"
    assert connection.reload.revoked?
  end

  test "a restored copy offers Forget locally and no Disconnect; keys from another install say to pair again" do
    connection, = link_connection
    Link::Connection.active.update_all(status: "paused", status_reason: "restore", paused_at: Time.current)
    other = ActiveSupport::MessageEncryptor.new(SecureRandom.random_bytes(ActiveSupport::MessageEncryptor.key_len))
    connection.update_columns(outgoing_token_ciphertext: other.encrypt_and_sign(Link::Credentials.new_token))

    sign_in members(:owner)
    visit connected_apps_path
    within "##{dom_id(connection)}" do
      assert_text "Paused by a restore"
      assert_text "Pair again."
      assert_text "SECRET_KEY_BASE"
      assert_button "Forget locally"
      assert_button "Resume"
      assert_no_button "Disconnect"
    end
  end

  test "the owner resumes everything a restore paused from Admin" do
    project = projects(:alpha)
    webhook, = Webhook.add(project: project, by: members(:owner), url: "https://hooks.example.com/cairn", events: [ "card.created" ])
    webhook.update_columns(active: false, paused_by_restore_at: Time.current)

    sign_in members(:owner)
    visit project_webhooks_path(project)
    within("##{dom_id(webhook)}") { assert_text "Paused by a restore" }

    visit admin_path
    within "#restore-pauses" do
      assert_text "Paused by a restore"
      assert_link project.name
      accept_question("Resume everything the restore paused? Only do this on the live install.") { click_on "Resume all" }
    end
    assert_text "Resumed everything the restore paused."
    assert_no_selector "#restore-pauses"
    assert webhook.reload.active?
  end

  private
    def dom_id(*args)
      ActionView::RecordIdentifier.dom_id(*args)
    end
end
