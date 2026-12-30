require "application_system_test_case"

class AccountsTest < ApplicationSystemTestCase
  test "first run, invite, join, remove" do
    empty_install

    visit root_path
    assert_selector "h1", text: "Set up Cairn"
    fill_in "Your name", with: "First Owner"
    fill_in "Email address", with: "first@example.com"
    fill_in "Password", with: "ownerpass", match: :prefer_exact
    fill_in "Password again", with: "ownerpass"
    click_on "Create the owner"
    assert_text "You are the owner"

    open_menu "Account"
    click_on "Members"
    click_on "Make an invitation link"
    link = find("code.invite-link").text
    sign_out
    assert_selector "h1", text: "Sign in"

    visit link
    assert_text "First Owner invited you"
    fill_in "Your name", with: "Second Person"
    fill_in "Email address", with: "second@example.com"
    fill_in "Password", with: "secondpass", match: :prefer_exact
    fill_in "Password again", with: "secondpass"
    click_on "Join"
    assert_text "Welcome to Cairn, Second Person"
    open_menu "Account"
    assert_no_link "Members"
    click_on "Sign out"

    visit link
    assert_selector "h1", text: "does not work"

    sign_in_with "first@example.com", "ownerpass"
    open_menu "Account"
    click_on "Members"
    within("li[id^='member_']", text: "Second Person") do
      open_menu "More actions for Second Person"
      accept_question("Remove Second Person? They will be signed out and cannot sign in again.") { click_on "Remove" }
    end
    assert_text "Second Person is removed"
  end

  test "Copy says so only when it copied" do
    invitation = Invitation.create!(created_by: members(:owner))
    sign_in members(:owner)
    visit members_path
    assert_real_page
    execute_script <<~JS
      Object.defineProperty(navigator, "clipboard", { value: undefined, configurable: true });
      document.execCommand = function () { return window.copies === true; };
    JS
    within("#invitation_#{invitation.id}") do
      find("[data-controller='clipboard']").click
      assert_button "Not copied"
      assert_no_button "Copied", exact: true
      assert_button "Copy link", wait: 10

      execute_script "window.copies = true"
      click_button "Copy link"
      assert_button "Copied", exact: true
    end
  end

  test "profile: change name and password" do
    sign_in members(:person)
    open_menu "Account"
    click_on "Profile"
    fill_in "Your name", with: "Pat Changed"
    click_on "Save profile"
    assert_text "Your profile is saved"
    assert_selector ".account-menu__name", text: "Pat Changed", visible: :all

    fill_in "Current password", with: "password123"
    fill_in "New password", with: "changed123"
    fill_in "New password again", with: "changed123"
    click_on "Change password"
    assert_text "Your password is changed"

    sign_out
    sign_in_with "pat@example.com", "changed123"
    assert_selector ".account-menu__name", text: "Pat Changed", visible: :all
  end
end
