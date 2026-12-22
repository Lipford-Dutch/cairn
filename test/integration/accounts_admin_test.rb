require "test_helper"

# Running the accounts without a console (issue #96): handing over ownership,
# changing an email address, invitations made for one address, and the list
# of public links on Admin and each project's People page.
class AccountsAdminTest < ActionDispatch::IntegrationTest
  include ActionView::RecordIdentifier

  # Ownership

  test "the owner hands ownership to another person after their password, and stays on every project" do
    owner, pat = members(:owner), members(:person)
    sign_in_as owner

    patch ownership_member_path(pat), params: { current_password: "wrong-password" }
    assert_response :unprocessable_entity
    assert_select ".form-errors", /not your current password/
    assert owner.reload.owner?

    patch ownership_member_path(pat), params: { current_password: "password123" }
    assert_redirected_to root_path
    assert pat.reload.owner?
    assert_not owner.reload.owner?
    assert_equal 1, Member.where(owner: true).count
    Project.find_each { |project| assert Access.new(owner).change?(project) || project.archived?, project.name }
    assert Access.new(owner).team_on?(projects(:beta))

    get members_path
    assert_response :forbidden
  end

  test "connected apps go to the new owner, and keep working after the old one is removed" do
    owner, pat = members(:owner), members(:person)
    connection, = techat_connection
    link_room(connection, projects(:alpha))
    _code, code = Link::PairingCode.mint!(by: owner, scopes: %w[ previews:read ])
    owner.hand_over_ownership!(to: pat, password: "password123")
    owner.reload.remove!(by: pat.reload)

    assert_nil Link::PairingCode.find_usable(code), "a code the old owner made would pair an app in their name"
    assert_equal pat, connection.reload.created_by
    body = link_fixture("valid/cairn-techat-item-create-request/#{Dir.children(LINK_FIXTURES.join("valid/cairn-techat-item-create-request")).min}")
    body["project_id"] = projects(:alpha).id.to_s
    body.delete("target_id")
    body["external_ref"].merge!("app" => "techat", "url" => "#{TECHAT_ORIGIN}/rooms/14/messages/9")
    assert Link::ItemCreate.new(connection).call(projects(:alpha).id.to_s, body)[:created]
  end

  test "no one but the owner hands over ownership, and never to a client-only account or an agent" do
    sign_in_as members(:person)
    patch ownership_member_path(members(:teammate)), params: { current_password: "password123" }
    assert_response :forbidden
    assert members(:owner).reload.owner?

    clara = Member.create!(name: "Clara Client", email_address: "clara@example.com", password: "password123")
    projects(:beta).memberships.create!(member: clara, role: "client")
    assert_raises(NotAllowed) { members(:owner).hand_over_ownership!(to: clara.reload, password: "password123") }
    assert_raises(NotAllowed) { members(:owner).hand_over_ownership!(to: members(:removed), password: "password123") }
    assert_not clara.reload.owner?

    sign_in_as members(:owner)
    patch ownership_member_path(members(:pats_agent)), params: { current_password: "password123" }
    assert_response :not_found
  end

  # Email

  test "a person changes their own email with their current password" do
    pat = members(:person)
    sign_in_as pat

    patch email_profile_path, params: { member: { email_address: "pat.new@example.com", current_password: "nope-nope" } }
    assert_response :unprocessable_entity
    assert_select ".form-errors", /Current password is not right/
    assert_equal "pat@example.com", pat.reload.email_address

    patch email_profile_path, params: { member: { email_address: "owner@example.com", current_password: "password123" } }
    assert_response :unprocessable_entity
    assert_select ".form-errors", /already been taken/

    patch email_profile_path, params: { member: { email_address: " Pat.New@Example.com ", current_password: "password123" } }
    assert_redirected_to profile_path
    assert_equal "pat.new@example.com", pat.reload.email_address
    assert Member.sign_in(email_address: "pat.new@example.com", password: "password123")
  end

  test "the owner changes anyone's email; no one else changes someone else's" do
    pat = members(:person)
    sign_in_as members(:owner)
    get edit_member_path(pat)
    assert_response :success
    assert_select "#member-email-form input[name='member[email_address]'][value='pat@example.com']"

    patch member_path(pat), params: { member: { email_address: "not an email" } }
    assert_response :unprocessable_entity
    patch member_path(pat), params: { member: { email_address: "pat.fixed@example.com" } }
    assert_redirected_to members_path
    assert_equal "pat.fixed@example.com", pat.reload.email_address

    sign_in_as members(:teammate)
    patch member_path(pat), params: { member: { email_address: "sam.took@example.com" } }
    assert_response :forbidden
    assert_raises(NotAllowed) { pat.change_email(to: "x@example.com", by: members(:teammate)) }
  end

  # Invitations made for one address

  test "an invitation may carry the invitee's address, filled in and fixed on the join form" do
    sign_in_as members(:owner)
    post invitations_path, params: { email_address: " Jo@Example.com " }
    invitation = Invitation.newest_first.first
    assert_equal "jo@example.com", invitation.email_address
    get members_path
    assert_select "##{dom_id(invitation)}", /For jo@example.com/
    delete session_path

    get join_path(invitation.token)
    assert_select "input[name='member[email_address]'][readonly][value='jo@example.com']"
    post join_path(invitation.token), params: { member: { name: "Jo", email_address: "someone.else@example.com", password: "joinerpass", password_confirmation: "joinerpass" } }
    assert_redirected_to root_path
    assert Member.exists?(email_address: "jo@example.com")
    assert_not Member.exists?(email_address: "someone.else@example.com")
  end

  test "an invitation for an address already in Cairn is refused, pointing at a removed person's restore" do
    sign_in_as members(:owner)
    assert_no_difference("Invitation.count") { post invitations_path, params: { email_address: "pat@example.com" } }
    follow_redirect!
    assert_select ".flash--alert", /already used by someone in Cairn/

    assert_no_difference("Invitation.count") { post invitations_path, params: { email_address: members(:removed).email_address } }
    follow_redirect!
    assert_select ".flash--alert", /restore them instead/

    assert_difference("Invitation.count") { post invitations_path, params: { email_address: "" } }
    assert_nil Invitation.newest_first.first.email_address
  end

  # Public links

  test "Admin lists every live public link, with who made it, and revokes one there" do
    card_link, = ShareLink.issue!(shareable: cards(:frame_walls), by: members(:person), expires_in: 7.days)
    beta_link, = ShareLink.issue!(shareable: messages(:beta_news), by: members(:other))
    revoked, = ShareLink.issue!(shareable: cards(:hang_doors), by: members(:person))
    revoked.revoke!(by: members(:person))
    expired, = ShareLink.issue!(shareable: notes(:spec), by: members(:person), expires_in: 1.day)
    expired.update_column(:expires_at, 1.minute.ago)

    sign_in_as members(:owner)
    get admin_path
    assert_select "#public-links" do
      assert_select "##{dom_id(card_link, :public)}", /Frame the walls.*in Alpha Build.*shared by Pat Person.*expires/m
      assert_select "##{dom_id(beta_link, :public)}", /never expires/
      assert_select "##{dom_id(revoked, :public)}", count: 0
      assert_select "##{dom_id(expired, :public)}", count: 0
    end

    delete project_share_link_path(projects(:beta), beta_link, from: "admin")
    assert_redirected_to admin_path(anchor: "public-links")
    assert beta_link.reload.revoked?
  end

  test "a project's People page lists that project's live links for its team, and revokes there" do
    alpha_link, = ShareLink.issue!(shareable: cards(:frame_walls), by: members(:person))
    beta_link, = ShareLink.issue!(shareable: messages(:beta_news), by: members(:other))

    sign_in_as members(:teammate)
    get project_people_path(projects(:alpha))
    assert_select "#public-links" do
      assert_select "##{dom_id(alpha_link, :public)}", /Frame the walls.*shared by Pat Person/m
      assert_select "##{dom_id(beta_link, :public)}", count: 0
      assert_select "button", text: "Revoke"
    end

    delete project_share_link_path(projects(:alpha), alpha_link, from: "people")
    assert_redirected_to project_people_path(projects(:alpha), anchor: "public-links")
    assert alpha_link.reload.revoked?
    get project_people_path(projects(:alpha))
    assert_select "#public-links", /Nothing in this project has a public link/
  end

  # Files through a share link

  test "a doc's share link serves only the files its current text shows, not an earlier version's" do
    note = notes(:spec)
    old_file = upload_file("photo.png", by: members(:person))
    new_file = upload_file("photo.png", by: members(:person))
    assert note.revise(by: members(:person), title: note.title, body: "<p>First</p>#{embed(old_file)}")
    assert note.revise(by: members(:person), title: note.title, body: "<p>Second</p>#{embed(new_file)}")
    assert_includes Upload.items(old_file), note, "an earlier version still holds the old file"

    _link, token = ShareLink.issue!(shareable: note, by: members(:person))
    get "#{file_url(new_file)}?share_token=#{token}"
    assert_response :success
    get "#{file_url(old_file)}?share_token=#{token}"
    assert_response :not_found

    # The team still reads it through the note's history.
    sign_in_as members(:person)
    get file_url(old_file)
    assert_response :success
  end
  # Round 1 review

  test "two handovers racing each other leave one owner, and the database refuses a second" do
    first = Member.find(members(:owner).id)
    stale = Member.find(members(:owner).id)
    first.hand_over_ownership!(to: members(:person), password: "password123")
    assert_raises(NotAllowed) { stale.hand_over_ownership!(to: members(:teammate), password: "password123") }
    assert_equal [ "pat@example.com" ], Member.where(owner: true).pluck(:email_address)

    assert_raises(ActiveRecord::RecordNotUnique) { members(:teammate).update_column(:owner, true) }
  end

  test "changing an email makes a reset link sent to the old address useless" do
    pat = members(:person)
    old_token = pat.generate_token_for(:password_reset)
    assert_equal pat, Member.find_by_token_for(:password_reset, old_token)

    sign_in_as members(:owner)
    patch member_path(pat), params: { member: { email_address: "pat.safe@example.com" } }
    assert_redirected_to members_path
    delete session_path

    patch password_reset_path(old_token), params: { member: { password: "hijacked123", password_confirmation: "hijacked123" } }
    assert_redirected_to new_password_reset_path
    assert_nil Member.sign_in(email_address: "pat.safe@example.com", password: "hijacked123")
    assert Member.sign_in(email_address: "pat.safe@example.com", password: "password123")
  end

  test "changing your email signs out your other sessions; the owner changing it signs out all of them" do
    pat = members(:person)
    other = pat.sessions.create!(user_agent: "Other browser")
    sign_in_as pat
    mine = Current.session
    patch email_profile_path, params: { member: { email_address: "pat.new@example.com", current_password: "password123" } }
    assert_redirected_to profile_path
    assert_not Session.exists?(other.id)
    assert Session.exists?(mine.id)
    get profile_path
    assert_response :success

    sign_in_as members(:owner)
    patch member_path(pat), params: { member: { email_address: "pat.newer@example.com" } }
    assert_empty pat.sessions.reload
  end

  test "the owner's own address goes to their profile, not the Members page" do
    owner = members(:owner)
    sign_in_as owner
    get edit_member_path(owner)
    assert_redirected_to profile_path(anchor: "email-form")
    patch member_path(owner), params: { member: { email_address: "olive.new@example.com" } }
    assert_redirected_to profile_path(anchor: "email-form")
    assert_equal "owner@example.com", owner.reload.email_address
  end

  test "a link to a card on an archived board is closed, and still revocable by the team" do
    card = cards(:frame_walls)
    link, token = ShareLink.issue!(shareable: card, by: members(:person))
    card.board.archive!(by: members(:person))

    assert_not link.reload.open?
    assert_not_includes ShareLink.live, link
    get share_path(token: token)
    assert_response :not_found

    sign_in_as members(:owner)
    delete project_share_link_path(projects(:alpha), link, from: "admin")
    assert_redirected_to admin_path(anchor: "public-links")
    assert link.reload.revoked?
  end
end
