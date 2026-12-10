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
end
