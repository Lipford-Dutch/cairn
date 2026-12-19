require "application_system_test_case"

# The owner pairs an app from Admin (Link v1): the screen starts empty and
# names no other app, makes a code shown once, and lists a connection with
# what it may do, to pause and forget locally.
class ConnectedAppsTest < ApplicationSystemTestCase
  test "the owner makes a pairing code and manages a connection" do
    sign_in members(:owner)
    visit admin_path
    click_on "Connected apps"
    assert_selector "h1", text: "Connected apps"
    assert_text "Connect another app by its address."

    find("#link-pair summary").click
    uncheck "Start a project when a person there asks"
    uncheck "Add a card or to-do to a linked project when a person there sends one"
    click_on "Make a pairing code"
    assert_text "Pairing code made"
    code = find("#link-pairing-code .link-code__value").text
    assert_match Link::Credentials::CODE, code
    assert_equal %w[ previews:read events:read events:write ], Link::PairingCode.sole.scopes

    connection, = link_connection
    visit connected_apps_path
    assert_no_selector "#link-pairing-code"
    within "##{ActionView::RecordIdentifier.dom_id(connection)}" do
      assert_text "Rapport"
      assert_text "Active"
      click_on "Pause"
    end
    assert_text "Paused Rapport."
    within("##{ActionView::RecordIdentifier.dom_id(connection)}") do
      accept_confirm { click_on "Forget locally" }
    end
    assert_text "Forgot Rapport here"
    assert connection.reload.revoked?
  end
end
