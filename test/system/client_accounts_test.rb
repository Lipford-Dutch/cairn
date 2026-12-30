require "application_system_test_case"

# Client accounts and people lists, driven in the browser (2026-12-21 review,
# B7, B8, B9, B13, B22, D14, D15 and the flat-team confirmations). Each one
# works, not only renders.
class ClientAccountsBrowserTest < ApplicationSystemTestCase
  setup do
    @alpha = projects(:alpha)
    @clara = Member.create!(name: "Clara Client", email_address: "clara@example.com", password: "password123")
    projects(:beta).memberships.create!(member: @clara, role: "client")
  end

  test "the invitation form asks for a role only once a project is chosen" do
    sign_in members(:owner)
    visit members_path
    assert_no_field "Role"

    select "Alpha Build", from: "Project (optional)"
    select "Client", from: "Role"
    select "Workspace only", from: "Project (optional)"
    assert_no_field "Role"
    click_on "Make an invitation link"
    assert_text "Invitation link made"
    invitation = Invitation.newest_first.first
    assert_nil invitation.project
    assert_equal "member", invitation.role

    select "Alpha Build", from: "Project (optional)"
    select "Client", from: "Role"
    click_on "Make an invitation link"
    assert_text "Alpha Build (client)"
  end

  test "choosing a client elsewhere on the People tab chooses Client for them" do
    sign_in members(:owner)
    visit project_people_path(@alpha)
    select "Clara Client (client elsewhere)", from: "Add someone"
    assert_equal "client", find_field("As").value
    select "Quinn Other", from: "Add someone"
    assert_equal "member", find_field("As").value

    select "Clara Client (client elsewhere)", from: "Add someone"
    click_on "Add to project"
    assert_text "Clara Client is on the project as a client."
    assert @alpha.memberships.find_by(member: @clara).client?
  end

  test "removing someone from a project asks first, and nothing happens on cancel" do
    sign_in members(:person)
    visit project_people_path(@alpha)
    within("##{ActionView::RecordIdentifier.dom_id(memberships(:sam_on_alpha))}") do
      open_menu "More actions for Sam Teammate"
      dismiss_question("Remove Sam Teammate from Alpha Build? Their agents leave with them.") { click_on "Remove from project" }
    end
    assert @alpha.memberships.exists?(member: members(:teammate))
    within("##{ActionView::RecordIdentifier.dom_id(memberships(:sam_on_alpha))}") do
      open_menu "More actions for Sam Teammate"
      accept_question("Remove Sam Teammate from Alpha Build? Their agents leave with them.") { click_on "Remove from project" }
    end
    assert_text "Sam Teammate is off the project."
  end

  test "the owner restores a removed person from the folded Removed list" do
    sign_in members(:owner)
    visit members_path
    assert_no_button "Restore Rory Removed"
    find("summary", text: "Removed (1)").click
    accept_question("Restore Rory Removed? They can sign in again.") { click_on "Restore" }
    assert_text "Rory Removed is restored and can sign in again."
    assert members(:removed).reload.active?
    assert_no_selector "summary", text: /Removed \(/
  end

  test "a client sees no vote, a dock of Projects alone, and a profile without agents" do
    card = cards(:frame_walls)
    card.update!(visible_to_clients: true)
    card.start_vote(by: members(:person)).cast_ballot(by: members(:person), choice: "block", note: "deposit not paid")
    @alpha.memberships.create!(member: @clara, role: "client")
    projects(:beta).memberships.find_by(member: @clara).destroy!

    sign_in @clara
    visit project_card_path(@alpha, card)
    assert_selector "h1", text: "Frame the walls"
    assert_no_selector ".vote-panel"
    assert_no_text "deposit not paid"

    within(".dock__nav") do
      assert_link "Projects"
      assert_no_link "Next"
      assert_no_link "Mine"
      assert_no_link "Calendar"
      assert_no_link "Activity"
    end

    visit profile_path
    assert_selector "h2", text: "Password"
    assert_no_selector "#account-menu a", text: "Agents", visible: :all
    assert_no_selector "h2", text: "Your agents"
  end

  test "a new message offers only the team to notify" do
    @alpha.memberships.create!(member: @clara, role: "client")
    sign_in members(:person)
    visit new_project_message_path(@alpha)
    within("fieldset.notify-picker") do
      assert_text "Sam Teammate"
      assert_no_text "Clara Client"
    end
  end

  test "the public share page says who shared it, mentions plainly, and shows steps as read-only checkboxes" do
    card = cards(:frame_walls)
    card.revise(by: members(:person),
      description: %(<p>Thanks <action-text-attachment sgid="#{members(:teammate).attachable_sgid}" content-type="application/vnd.cairn.mention"></action-text-attachment> for the review</p>))
    _link, token = ShareLink.issue!(shareable: card, by: members(:person))

    visit share_path(token: token)
    assert_selector "h1", text: "Frame the walls"
    assert_text "Thanks @Sam Teammate for the review"
    assert_text "Shared read-only from Cairn by Pat Person"
    assert_selector ".share-item__steps input[type=checkbox][disabled]", count: 3
    assert find_field("Lay out the plates", disabled: true).checked?
    assert_not find_field("Cut the studs", disabled: true).checked?
    assert_no_match(/sgid=/, page.html)
  end

  test "a client invitation whose project was deleted shows Project gone and offers no link" do
    invitation = Invitation.issue!(by: members(:owner), project: projects(:beta), role: "client")
    invitation.update_column(:project_id, nil)

    sign_in members(:owner)
    visit members_path
    within("##{ActionView::RecordIdentifier.dom_id(invitation)}") do
      assert_text "Project gone"
      assert_no_button "Copy link"
    end
    visit join_path(invitation.token)
    assert_selector "h1", text: "This invitation's project is gone"
  end
end
