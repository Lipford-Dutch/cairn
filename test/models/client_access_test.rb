require "test_helper"

# Client access (v0.4, PLAN row 17): a client sees the project and only the
# items shown to clients, comments on those, and changes nothing else.
class ClientAccessTest < ActiveSupport::TestCase
  setup do
    @alpha = projects(:alpha)
    @quinn = members(:other)
    @alpha.memberships.create!(member: @quinn, role: "client")
    @shown = cards(:frame_walls).tap { |card| card.update!(visible_to_clients: true) }
    @hidden = cards(:hang_doors)
    @access = Access.new(@quinn)
  end

  test "a client sees the project but not the team's items" do
    assert @access.see?(@alpha)
    assert @access.client_on?(@alpha)
    assert_not @access.team_on?(@alpha)
    assert_not @access.see?(@hidden)
    assert_not @access.see?(boards(:alpha_board))
    assert_not @access.see?(messages(:kickoff))
    assert_not @access.see?(notes(:spec))
    assert_not @access.see?(todo_lists(:punch))
    assert_not @access.see?(todos(:nails))
  end

  test "a client sees what is shown to them, with its steps, to-dos and comments" do
    assert @access.see?(@shown)
    assert @access.see?(steps(:layout))
    todo_lists(:punch).update!(visible_to_clients: true)
    assert @access.see?(todo_lists(:punch))
    assert @access.see?(todos(:nails))
    comment = @shown.comment(by: members(:person), body: "<p>For the client</p>")
    assert @access.see?(comment)
    assert_not @access.see?(@hidden.comment(by: members(:person), body: "<p>Internal</p>"))
  end

  test "a client never sees a draft, even one marked visible" do
    draft = messages(:pats_draft)
    draft.update_columns(visible_to_clients: true)
    assert_not @access.see?(draft)
    assert_not_includes @access.readable(@alpha.messages), draft
  end

  test "readable narrows a client's messages and notes to those shown to them" do
    messages(:kickoff).update!(visible_to_clients: true)
    assert_equal [ messages(:kickoff) ], @access.readable(@alpha.messages).to_a
    assert_empty @access.readable(@alpha.notes)
    # Quinn is on the team at Beta: everything published there is readable.
    assert_includes @access.readable(Message.all), messages(:beta_news)
  end

  test "a client changes nothing but may comment on what they see, and edit their own comment" do
    assert_not @access.change?(@alpha)
    assert_not @access.change?(@shown)
    assert @access.comment_on?(@shown)
    assert_not @access.comment_on?(@hidden)

    comment = @shown.comment(by: @quinn, body: "<p>Looks good</p>")
    assert comment.persisted?
    assert Access.new(@quinn).change?(comment)
    assert comment.revise(by: @quinn, body: "<p>Looks great</p>")
    assert_raises(NotAllowed) { @hidden.comment(by: @quinn, body: "<p>Peek</p>") }
    assert_raises(NotAllowed) { @shown.revise(by: @quinn, title: "Renamed") }
    assert_raises(NotAllowed) { @alpha.add_member!(members(:teammate), by: @quinn) }
    assert_raises(NotAllowed) { boards(:alpha_board).columns.first.add_card(by: @quinn, title: "Sneaky") }
  end

  test "a client comments on a to-do on a list shown to them" do
    assert_raises(NotAllowed) { todos(:nails).comment(by: @quinn, body: "<p>Hi</p>") }
    todo_lists(:punch).update!(visible_to_clients: true)
    assert todos(:nails).reload.comment(by: @quinn, body: "<p>Hi</p>").persisted?
  end

  test "a file is seen by a client only through an item shown to them" do
    blob = upload_file("photo.png", by: members(:person))
    @hidden.revise(by: members(:person), description: "<p>Plan</p>#{embed(blob)}")
    assert_not @access.see_file?(blob)
    @hidden.update!(visible_to_clients: true)
    assert Access.new(@quinn).see_file?(blob)
  end

  test "team pages that gather by project leave a client's project out" do
    assert_equal [ projects(:beta).id ], @access.team_projects.ids
    now = Time.current
    CardAssignment.insert_all([ { card_id: cards(:pour_footing).id, member_id: @quinn.id, created_at: now, updated_at: now } ])
    assert_empty Assignments.new(@quinn).items.select { |item| item.project == @alpha }
    assert_empty Overview.new(@quinn).rows.select { |row| row.project == @alpha }
  end

  test "only a person can be a client, never the owner, and a client is not assignable" do
    agent = members(:pats_agent)
    membership = @alpha.memberships.new(member: agent, role: "client")
    assert_not membership.valid?
    assert_raises(NotAllowed) { @alpha.add_member!(members(:owner), by: members(:person), role: "client") }
    assert_not_includes @shown.assignable_members, @quinn
  end

  test "making someone a client takes their agents off the project, and a client's agent sees nothing" do
    agent = members(:pats_agent)
    @alpha.add_member!(agent, by: members(:person))
    pat = @alpha.memberships.find_by(member: members(:person))
    @alpha.change_role!(pat, role: "client", by: members(:teammate))
    assert pat.reload.client?
    assert_not @alpha.memberships.exists?(member: agent)

    @alpha.memberships.create!(member: agent)
    assert_not Access.new(agent).see?(@alpha)
  end

  test "the install's owner is never a client" do
    assert_not Access.new(members(:owner)).client_on?(@alpha)
    assert Access.new(members(:owner)).see?(@hidden)
  end

  test "a client-only account cannot create workspace projects or folders" do
    client_only = Member.create!(name: "Client Only", email_address: "client-only@example.com",
      password: "password123", password_confirmation: "password123")
    @alpha.memberships.create!(member: client_only, role: "client")

    client_access = Access.new(client_only)
    assert_not client_access.create_project?
    assert_not client_access.create_folder?
    assert_raises(NotAllowed) { Project.start(by: client_only, name: "Blocked") }
    assert_raises(NotAllowed) { ProjectFolder.make(by: client_only, name: "Blocked Folder") }

    # Quinn is a client on Alpha AND a team member on Beta, so Quinn can still create projects/folders.
    assert @access.create_project?
    assert @access.create_folder?
  end
end
