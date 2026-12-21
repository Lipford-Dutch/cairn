require "test_helper"

class InvitationTest < ActiveSupport::TestCase
  def details(email = "joiner@example.com")
    { name: "Jo Joiner", email_address: email, password: "joinerpass", password_confirmation: "joinerpass" }
  end

  test "the owner issues a link that expires after the lifetime" do
    invitation = Invitation.issue!(by: members(:owner))
    assert_equal 32, invitation.token.length
    assert_in_delta Invitation::LIFETIME.from_now, invitation.expires_at, 5
    assert invitation.usable?
  end

  test "only the owner issues and revokes" do
    assert_raises(NotAllowed) { Invitation.issue!(by: members(:person)) }
    assert_raises(NotAllowed) { invitations(:open).revoke!(by: members(:person)) }
    assert invitations(:open).reload.usable?
  end

  test "an invite is used once" do
    invitation = invitations(:open)
    member = invitation.accept!(**details)

    assert member.persisted?
    assert member.person?
    assert_not member.owner?
    assert_equal :used, invitation.reload.status
    assert_equal member, invitation.used_by
    assert_raises(Invitation::Unusable) { invitation.accept!(**details("second@example.com")) }
    assert_not Member.exists?(email_address: "second@example.com")
  end

  test "an expired invite cannot be used" do
    assert_equal :expired, invitations(:expired).status
    assert_raises(Invitation::Unusable) { invitations(:expired).accept!(**details) }
  end

  test "an invite expires once its lifetime passes" do
    invitation = Invitation.issue!(by: members(:owner))
    travel Invitation::LIFETIME + 1.minute do
      assert_raises(Invitation::Unusable) { invitation.accept!(**details) }
    end
  end

  test "a revoked invite cannot be used" do
    invitation = invitations(:open)
    invitation.revoke!(by: members(:owner))
    assert_equal :revoked, invitation.status
    assert_raises(Invitation::Unusable) { invitation.accept!(**details) }
  end

  test "invalid details do not use up the invite" do
    member = invitations(:open).accept!(**details.merge(password_confirmation: "different"))
    assert_not member.persisted?
    assert invitations(:open).reload.usable?
  end

  test "revoking a used invite leaves it used" do
    invitations(:used).revoke!(by: members(:owner))
    assert_equal :used, invitations(:used).reload.status
  end

  test "a project- and role-scoped invite adds the joiner to the project with that role" do
    invitation = Invitation.issue!(by: members(:owner), project: projects(:alpha), role: "client")
    assert_equal projects(:alpha), invitation.project
    assert_equal "client", invitation.role

    member = invitation.accept!(**details("client-joiner@example.com"))
    assert member.persisted?
    membership = projects(:alpha).memberships.find_by(member: member)
    assert membership.present?
    assert membership.client?
  end

  test "an invalid role is rejected when issuing an invite" do
    assert_raises(ActiveRecord::RecordInvalid) do
      Invitation.issue!(by: members(:owner), project: projects(:alpha), role: "admin")
    end
  end

  test "a client invitation must name a project" do
    error = assert_raises(ActiveRecord::RecordInvalid) { Invitation.issue!(by: members(:owner), role: "client") }
    assert_match(/Choose a project for a client invitation/, error.message)
  end

  test "a client invitation whose project is gone makes no account at all" do
    invitation = Invitation.issue!(by: members(:owner), project: projects(:beta), role: "client")
    # The foreign key nullifies project_id when the project is deleted.
    invitation.update_column(:project_id, nil)

    assert invitation.reload.project_gone?
    assert_equal :project_gone, invitation.status
    assert_not invitation.usable?
    assert_no_difference("Member.count") do
      assert_raises(Invitation::ProjectGone) { invitation.accept!(**details("orphan@example.com")) }
    end
    assert_nil invitation.reload.used_at
  end

  test "joining with a removed person's email says to ask the owner to restore it" do
    member = invitations(:open).accept!(**details(members(:removed).email_address))

    assert_not member.persisted?
    assert_includes member.errors.full_messages, "That email belongs to an account that was removed. Ask the owner to restore your account."
    assert_not member.errors.of_kind?(:email_address, :taken)
    assert invitations(:open).reload.usable?
  end

  test "joining with an active person's email is still just taken" do
    member = invitations(:open).accept!(**details(members(:person).email_address))
    assert member.errors.of_kind?(:email_address, :taken)
  end
end
