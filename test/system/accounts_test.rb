require "application_system_test_case"

class AccountsTest < ApplicationSystemTestCase
  test "first run, invite, join, remove" do
    empty_install

    visit root_path
    assert_selector "h1", text: "Set up pmb"
    fill_in "Your name", with: "First Owner"
    fill_in "Email address", with: "first@example.com"
    fill_in "Password", with: "ownerpass", match: :prefer_exact
    fill_in "Password again", with: "ownerpass"
    click_on "Create the owner"
    assert_text "You are the owner"

    click_on "Members"
    click_on "Make an invitation link"
    link = find("code.invite-link").text
    click_on "Sign out"
    assert_selector "h1", text: "Sign in"

    visit link
    assert_text "First Owner invited you"
    fill_in "Your name", with: "Second Person"
    fill_in "Email address", with: "second@example.com"
    fill_in "Password", with: "secondpass", match: :prefer_exact
    fill_in "Password again", with: "secondpass"
    click_on "Join"
    assert_text "Welcome to pmb, Second Person"
    assert_no_link "Members"
    click_on "Sign out"

    visit link
    assert_selector "h1", text: "does not work"

    sign_in_with "first@example.com", "ownerpass"
    click_on "Members"
    within("li[id^='member_']", text: "Second Person") do
      open_menu "More actions for Second Person"
      accept_confirm { click_on "Remove" }
    end
    assert_text "Second Person is removed"
  end

  test "profile: change name and password" do
    sign_in members(:person)
    click_on "Pat Person"
    fill_in "Your name", with: "Pat Changed"
    click_on "Save name"
    assert_text "Your name is saved"
    assert_link "Pat Changed"

    fill_in "Current password", with: "password123"
    fill_in "New password", with: "changed123"
    fill_in "New password again", with: "changed123"
    click_on "Change password"
    assert_text "Your password is changed"

    click_on "Sign out"
    sign_in_with "pat@example.com", "changed123"
    assert_link "Pat Changed"
  end
end
