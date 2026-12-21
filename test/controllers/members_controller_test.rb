require "test_helper"

class MembersControllerTest < ActionDispatch::IntegrationTest
  include ActionView::RecordIdentifier

  test "the owner sees members and invitations" do
    sign_in_as members(:owner)
    get members_path
    assert_response :success
    assert_select "##{dom_id(members(:person))}", /Pat Person/
    assert_select "##{dom_id(members(:removed))}", count: 0
    assert_select "code.invite-link", text: join_url(invitations(:open).token)
    assert_select "button[data-controller='clipboard'][data-clipboard-text-value='#{join_url(invitations(:open).token)}']", text: "Copy link"
    assert_select "code.invite-link", text: join_url(invitations(:used).token), count: 0
  end

  test "other members may not see the owner page" do
    sign_in_as members(:person)
    get members_path
    assert_response :forbidden
  end

  test "the owner removes a member, who is signed out" do
    person = members(:person)
    person.sessions.create!
    sign_in_as members(:owner)

    delete member_path(person)
    assert_redirected_to members_path
    assert_not person.reload.active?
    assert_empty person.sessions
  end

  test "a member may not remove anyone" do
    sign_in_as members(:person)
    delete member_path(members(:owner))
    assert_response :forbidden
    assert members(:owner).reload.active?
  end

  test "the owner makes and revokes invitation links" do
    sign_in_as members(:owner)
    assert_difference("Invitation.count") { post invitations_path }
    assert_redirected_to members_path

    delete invitation_path(invitations(:open))
    assert_redirected_to members_path
    assert_equal :revoked, invitations(:open).reload.status
  end

  test "the owner makes a project- and role-scoped invitation link" do
    sign_in_as members(:owner)
    assert_difference("Invitation.count") do
      post invitations_path, params: { project_id: projects(:alpha).id, role: "client" }
    end
    assert_redirected_to members_path
    invitation = Invitation.newest_first.first
    assert_equal projects(:alpha), invitation.project
    assert_equal "client", invitation.role
  end

  test "a member may not make or revoke invitations" do
    sign_in_as members(:person)
    assert_no_difference("Invitation.count") { post invitations_path }
    assert_response :forbidden
    delete invitation_path(invitations(:open))
    assert_response :forbidden
    assert invitations(:open).reload.usable?
  end

  test "a workspace-only invitation is for the team, whatever role was sent" do
    sign_in_as members(:owner)
    post invitations_path, params: { project_id: "", role: "client" }
    assert_redirected_to members_path
    invitation = Invitation.newest_first.first
    assert_nil invitation.project
    assert_equal "member", invitation.role
  end

  test "the owner sees removed people folded away and restores one" do
    rory = members(:removed)
    sign_in_as members(:owner)
    get members_path
    assert_select "details#removed-members summary", text: "Removed (1)"
    assert_select "details#removed-members ##{dom_id(rory, :removed)}", /Rory Removed/
    assert_select "details#removed-members ##{dom_id(rory, :removed)} form[action='#{restore_member_path(rory)}'] button", text: "Restore"

    patch restore_member_path(rory)
    assert_redirected_to members_path
    assert rory.reload.active?
    assert_equal rory, Member.sign_in(email_address: rory.email_address, password: "password123")
  end

  test "only the owner restores, and only a removed person" do
    sign_in_as members(:person)
    patch restore_member_path(members(:removed))
    assert_response :forbidden
    assert_not members(:removed).reload.active?

    sign_in_as members(:owner)
    patch restore_member_path(members(:person))
    assert_response :forbidden
  end

  test "removing a person revokes the share links they made" do
    card = cards(:frame_walls)
    link, token = ShareLink.issue!(shareable: card, by: members(:person))
    get share_path(token: token)
    assert_response :success

    sign_in_as members(:owner)
    delete member_path(members(:person))
    assert link.reload.revoked?

    get share_path(token: token)
    assert_response :not_found
  end

  test "a client invitation whose project was deleted says Project gone, with no link to copy" do
    invitation = Invitation.issue!(by: members(:owner), project: projects(:beta), role: "client")
    invitation.update_column(:project_id, nil)

    sign_in_as members(:owner)
    get members_path
    assert_select "##{dom_id(invitation)}", text: /Project gone/
    assert_select "##{dom_id(invitation)} code.invite-link", count: 0
    assert_select "##{dom_id(invitation)} button[data-controller='clipboard']", count: 0
  end
end
