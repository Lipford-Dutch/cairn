require "application_system_test_case"

# Issue #96, driven in the browser: "View as client", the public links lists,
# handing over ownership, changing an email address, and an invitation made
# for one address. Each control is used, not only rendered.
class ClientViewAndAccountsBrowserTest < ApplicationSystemTestCase
  include ActionView::RecordIdentifier

  setup do
    @alpha = projects(:alpha)
    @clara = Member.create!(name: "Clara Client", email_address: "clara@example.com", password: "password123")
    @alpha.memberships.create!(member: @clara, role: "client")
    cards(:frame_walls).update!(visible_to_clients: true)
  end

  test "a team member views the project as a client would, read-only, and goes back" do
    sign_in members(:person)
    visit project_path(@alpha)
    assert_text "Build Board"
    open_menu
    click_on "View as client"

    within("#client-view-banner") { assert_text "You are viewing Alpha Build as a client would see it" }
    assert_text "You are a client on this project"
    assert_link "Frame the walls"
    assert_no_link "Hang the doors"
    assert_no_text "Build Board"
    assert_no_link "Edit"

    click_on "Frame the walls"
    assert_selector "h1", text: "Frame the walls"
    assert_selector "#client-view-banner"
    assert_no_selector "lexxy-editor"

    within("#client-view-banner") { click_on "Back to team view" }
    assert_text "Back to the team view."
    assert_no_selector "#client-view-banner"
    assert_text "Build Board"
  end

  test "the owner reads and revokes public links on Admin, and a team member on the People page" do
    alpha_link, = ShareLink.issue!(shareable: cards(:frame_walls), by: members(:person))
    beta_link, = ShareLink.issue!(shareable: messages(:beta_news), by: members(:other))

    sign_in members(:owner)
    visit admin_path
    within("##{dom_id(beta_link, :public)}") do
      assert_text "Beta Secret"
      assert_text "shared by Quinn Other"
      accept_question("Revoke this link? Anyone holding it loses the page.") { click_on "Revoke" }
    end
    assert_text "Share link revoked."
    assert_no_selector "##{dom_id(beta_link, :public)}"
    assert beta_link.reload.revoked?
    assert_selector "##{dom_id(alpha_link, :public)}"

    visit project_people_path(@alpha)
    within("##{dom_id(alpha_link, :public)}") { accept_question("Revoke this link? Anyone holding it loses the page.") { click_on "Revoke" } }
    assert_text "Nothing in this project has a public link."
    assert alpha_link.reload.revoked?
  end

  test "the owner changes someone's email and hands them ownership" do
    pat = members(:person)
    sign_in members(:owner)
    visit members_path
    within("##{dom_id(pat)}") do
      open_menu "More actions for Pat Person"
      click_on "Change email or make owner"
    end
    fill_in "Email address", with: "pat.fixed@example.com"
    click_on "Save email"
    assert_text "Pat Person now signs in with pat.fixed@example.com."
    assert_equal "pat.fixed@example.com", pat.reload.email_address

    within("##{dom_id(pat)}") do
      open_menu "More actions for Pat Person"
      click_on "Change email or make owner"
    end
    fill_in "Your current password", with: "wrong-password"
    accept_question("Make Pat Person the owner of Cairn? You become a member.") { click_on "Make Pat Person the owner" }
    assert_text "That is not your current password."
    assert_not pat.reload.owner?

    fill_in "Your current password", with: "password123"
    accept_question("Make Pat Person the owner of Cairn? You become a member.") { click_on "Make Pat Person the owner" }
    assert_text "Pat Person is now the owner of Cairn. You are a member."
    assert pat.reload.owner?
    assert_not members(:owner).reload.owner?
  end

  test "a person changes their own email on their profile" do
    sign_in members(:teammate)
    visit profile_path
    within("#email-form") do
      fill_in "Email address", with: "sam.new@example.com"
      fill_in "Your password", with: "password123"
      click_on "Change email"
    end
    assert_text "You now sign in with sam.new@example.com."
    assert_text "Signed in as sam.new@example.com."
  end

  test "an invitation made for an address fixes it on the join form" do
    sign_in members(:owner)
    visit members_path
    fill_in "Their email (optional)", with: "jo@example.com"
    click_on "Make an invitation link"
    assert_text "For jo@example.com"
    invitation = Invitation.newest_first.first
    find("summary[aria-label='Account']").click
    click_on "Sign out"

    visit join_path(invitation.token)
    assert_equal "jo@example.com", find_field("Email address", readonly: true).value
    fill_in "Your name", with: "Jo Joiner"
    fill_in "Password", with: "joinerpass"
    fill_in "Password again", with: "joinerpass"
    click_on "Join"
    assert_text "Welcome to Cairn, Jo Joiner."
    assert Member.exists?(email_address: "jo@example.com")
  end
  test "the invitation form keeps each field usable at desktop and phone widths" do
    sign_in members(:owner)
    [ 1440, 390 ].each do |width|
      page.current_window.resize_to(width, 900)
      visit members_path
      assert_field_fits "Project (optional)"
      assert_field_fits "Their email (optional)"
      assert_no_field "Role"
      select "Alpha Build", from: "Project (optional)"
      assert_field_fits "Role"
      assert_field_fits "Project (optional)"
    end
  end

  # The field is at least 10rem wide and its label sits on one line.
  def assert_field_fits(label)
    field = find_field(label)
    sizes = field.evaluate_script(<<~JS)
      (() => {
        const label = document.querySelector(`label[for="${this.id}"]`)
        const rem = parseFloat(getComputedStyle(document.documentElement).fontSize)
        const line = parseFloat(getComputedStyle(label).lineHeight) || rem * 1.5
        return { width: this.getBoundingClientRect().width / rem, labelLines: Math.round(label.getBoundingClientRect().height / line) }
      })()
    JS
    assert_operator sizes["width"], :>=, 10, "#{label} is #{sizes["width"]}rem wide"
    assert_equal 1, sizes["labelLines"], "#{label}'s label wraps"
  end
end
