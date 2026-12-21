require "test_helper"

class JoinsControllerTest < ActionDispatch::IntegrationTest
  def join_params(email = "joiner@example.com")
    { member: { name: "Jo Joiner", email_address: email, password: "joinerpass", password_confirmation: "joinerpass" } }
  end

  test "opening an invite lets a person choose a name and password and join" do
    get join_path(invitations(:open).token)
    assert_response :success
    assert_select "input[name='member[name]']"
    assert_select "input[name='member[password]']"

    post join_path(invitations(:open).token), params: join_params
    assert_redirected_to root_path
    assert cookies[:cairn_session_id].present?
    joiner = Member.find_by!(email_address: "joiner@example.com")
    assert_equal "Jo Joiner", joiner.name
    assert_not joiner.owner?
  end

  test "an invite works once" do
    token = invitations(:open).token
    post join_path(token), params: join_params
    delete session_path

    get join_path(token)
    assert_response :gone
    assert_no_difference("Member.count") { post join_path(token), params: join_params("again@example.com") }
    assert_response :gone
  end

  test "expired, revoked and unknown invites do not work" do
    [ invitations(:expired).token, invitations(:revoked).token, "no-such-token" ].each do |token|
      get join_path(token)
      assert_response :gone
      assert_select "h1", /does not work/
      assert_no_difference("Member.count") { post join_path(token), params: join_params }
      assert_response :gone
    end
  end

  test "invalid details show errors and keep the invite open" do
    post join_path(invitations(:open).token), params: join_params("pat@example.com")
    assert_response :unprocessable_entity
    assert_select ".form-errors", /Email address has already been taken/
    assert invitations(:open).reload.usable?
  end

  test "joining a project-scoped client invite grants client access and redirects to the project" do
    invitation = Invitation.issue!(by: members(:owner), project: projects(:alpha), role: "client")
    get join_path(invitation.token)
    assert_response :success
    assert_includes response.body, projects(:alpha).name

    post join_path(invitation.token), params: join_params("newclient@example.com")
    assert_redirected_to project_path(projects(:alpha))
    joiner = Member.find_by!(email_address: "newclient@example.com")
    assert Access.new(joiner).client_on?(projects(:alpha))
    assert_not Access.new(joiner).create_project?
  end

  test "a client invitation whose project is gone says so and makes no team account" do
    invitation = Invitation.issue!(by: members(:owner), project: projects(:beta), role: "client")
    invitation.update_column(:project_id, nil)

    get join_path(invitation.token)
    assert_response :gone
    assert_select "h1", text: "This invitation's project is gone"
    assert_no_difference("Member.count") { post join_path(invitation.token), params: join_params }
    assert_response :gone
  end

  test "a removed person's email is pointed to the owner, not told it is taken" do
    post join_path(invitations(:open).token), params: join_params(members(:removed).email_address)
    assert_response :unprocessable_entity
    assert_match "Ask the owner to restore your account.", response.body
    assert_no_match(/already been taken/, response.body)
  end
end
