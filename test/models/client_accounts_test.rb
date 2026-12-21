require "test_helper"

# Client-only accounts (a client somewhere, on no team) and the lists that
# offer people: nobody is made team by accident, and team-only things offer
# the team only (2026-12-21 review, B8, B12, B13, B22).
class ClientAccountsTest < ActiveSupport::TestCase
  setup do
    @alpha = projects(:alpha)
    @beta = projects(:beta)
    @clara = Member.create!(name: "Clara Client", email_address: "clara@example.com", password: "password123")
    @beta.memberships.create!(member: @clara, role: "client")
  end

  test "a client-only account is one with a client membership and no team one" do
    assert Access.new(@clara).client_only?
    assert_not Access.new(members(:person)).client_only?
    assert_not Access.new(members(:owner)).client_only?
    @alpha.memberships.create!(member: @clara)
    assert_not Access.new(@clara).client_only?
  end

  test "the owner's add list marks a client elsewhere; a team member does not see them by name" do
    assert_includes @alpha.addable_members(by: members(:owner)), @clara
    assert @alpha.client_only_member?(@clara)
    assert_not @alpha.client_only_member?(members(:other))

    assert_not_includes @alpha.addable_members(by: members(:person)), @clara
    assert_includes @alpha.addable_members(by: members(:person)), members(:other)
  end

  test "a team member sees a client they share a project with, and may add them only as a client" do
    @alpha.memberships.create!(member: @clara, role: "client")
    gamma = Project.create!(name: "Gamma", created_by: members(:person))
    gamma.memberships.create!(member: members(:person))
    assert_includes gamma.addable_members(by: members(:person)), @clara

    assert_raises(Project::Roster::ClientElsewhere) { gamma.add_member!(@clara, by: members(:person), role: "member") }
    assert_not Access.new(@clara).create_project?

    gamma.add_member!(@clara, by: members(:person), role: "client")
    assert gamma.memberships.find_by(member: @clara).client?
  end

  test "only the owner puts a client-only account on a team, by adding or moving them" do
    assert_raises(Project::Roster::ClientElsewhere) { @alpha.add_member!(@clara, by: members(:person), role: "member") }
    assert_not @alpha.memberships.exists?(member: @clara)

    membership = @alpha.add_member!(@clara, by: members(:person), role: "client")
    assert_raises(Project::Roster::ClientElsewhere) { @alpha.change_role!(membership, role: "member", by: members(:person)) }
    assert membership.reload.client?

    @alpha.change_role!(membership, role: "member", by: members(:owner))
    assert membership.reload.member?
    assert_not Access.new(@clara).client_only?
  end

  test "a team member still moves a client who is on a team elsewhere back to the team" do
    membership = @alpha.add_member!(members(:other), by: members(:person), role: "client")
    @alpha.change_role!(membership, role: "member", by: members(:person))
    assert membership.reload.member?
  end

  test "the @ list on an item not shown to clients, or a new one, is the team only" do
    @alpha.memberships.create!(member: @clara, role: "client")
    card = cards(:frame_walls)

    assert_includes @alpha.mentionable_members, @clara
    assert_not_includes @alpha.mentionable_members(on: card), @clara
    assert_not_includes @alpha.mentionable_members(on: Card.new), @clara
    assert_not_includes @alpha.mentionable_members(on: CheckInAnswer.new), @clara
    assert_includes @alpha.mentionable_members(on: card), members(:teammate)

    card.update!(visible_to_clients: true)
    assert_includes @alpha.mentionable_members(on: card), @clara
    assert_includes @alpha.mentionable_members(on: steps(:layout)), @clara
    assert_includes @alpha.mentionable_members(on: Comment.new(commentable: card)), @clara
  end

  test "a team-only message offers and tells the team only, and counts who was told" do
    @alpha.memberships.create!(member: @clara, role: "client")
    pat = members(:person)

    assert_not_includes Message.new(project: @alpha).notifiable_members(excluding: pat), @clara
    message = Message.write(project: @alpha, by: pat, title: "Team news", body: "<p>Hi</p>",
      notify_member_ids: [ @clara.id, members(:teammate).id ])
    assert message.persisted?
    assert_equal 1, message.notified_count

    shown = Message.new(project: @alpha, visible_to_clients: true)
    assert_includes shown.notifiable_members(excluding: pat), @clara
  end

  test "a check-in's default participants and a vote's default quorum are the team" do
    @alpha.memberships.create!(member: @clara, role: "client")
    check_in = CheckIn.start(project: @alpha, by: members(:person), question: "What did you do?")
    assert check_in.persisted?
    assert_not_includes check_in.participants, @clara
    assert_includes check_in.participants, members(:teammate)

    check_in.revise(by: members(:person), participant_ids: [ @clara.id, members(:person).id ])
    assert_equal [ members(:person) ], check_in.participants.reload.to_a

    solo = Project.create!(name: "Solo", created_by: members(:person))
    solo.memberships.create!(member: members(:person))
    solo.memberships.create!(member: @clara, role: "client")
    assert_equal 1, Vote.default_quorum(solo)
  end

  test "removing a person revokes their share links, and restoring them does not bring the links back" do
    link, _token = ShareLink.issue!(shareable: cards(:frame_walls), by: members(:person))
    other, _ = ShareLink.issue!(shareable: cards(:hang_doors), by: members(:teammate))

    members(:person).remove!(by: members(:owner))
    assert link.reload.revoked?
    assert_not link.open?
    assert_not other.reload.revoked?

    members(:person).restore!(by: members(:owner))
    assert members(:person).reload.active?
    assert link.reload.revoked?
  end

  test "only the owner restores, and only a removed person" do
    rory = members(:removed)
    assert_raises(NotAllowed) { rory.restore!(by: members(:person)) }
    assert_raises(NotAllowed) { members(:person).restore!(by: members(:owner)) }
    rory.restore!(by: members(:owner))
    assert rory.reload.active?
  end
end
