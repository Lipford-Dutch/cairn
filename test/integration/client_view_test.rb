require "test_helper"

# "View as client" (issue #96): a team member looks at a project as a client
# on it would, read-only, through the same Access answers a client gets.
class ClientViewTest < ActionDispatch::IntegrationTest
  setup do
    @alpha = projects(:alpha)
    @clara = Member.create!(name: "Clara Client", email_address: "clara@example.com", password: "password123")
    @alpha.memberships.create!(member: @clara, role: "client")
    @shown = cards(:frame_walls)
    @shown.update!(visible_to_clients: true)
    @hidden = cards(:hang_doors)
  end

  test "Access answers a client view of a project as it answers a client" do
    pat = members(:person)
    view = Access.new(pat, client_view: @alpha.id)
    client = Access.new(@clara)

    assert view.client_view?(@alpha)
    assert view.client_on?(@alpha)
    assert_not view.team_on?(@alpha)
    [ @shown, @hidden, @alpha ].each { |record| assert_equal client.see?(record), view.see?(record), record.inspect }
    assert_equal client.readable(@alpha.messages).ids.sort, view.readable(@alpha.messages).ids.sort
    assert_not_includes view.team_projects, @alpha

    # Read-only: not even a comment, which a client may make.
    assert client.comment_on?(@shown)
    assert_not view.comment_on?(@shown)
    assert_not view.change?(@shown)
    assert_not view.change?(@alpha)

    # Other projects are untouched.
    assert Access.new(members(:owner), client_view: @alpha.id).change?(projects(:beta))
  end

  test "a client view hides the viewer's own drafts, which no client could see" do
    pat = members(:person)
    draft = messages(:pats_draft)
    draft.update_column(:visible_to_clients, true)
    assert Access.new(pat).see?(draft)

    view = Access.new(pat, client_view: @alpha.id)
    assert_not view.see?(draft)
    assert_not_includes view.readable(@alpha.messages), draft
  end

  test "a client view is ignored for anyone not on the project's team" do
    assert_not Access.new(@clara, client_view: @alpha.id).client_view?(@alpha)
    assert_not Access.new(members(:other), client_view: @alpha.id).client_view?(@alpha)
    assert_not Access.new(members(:other), client_view: @alpha.id).see?(@alpha)
    assert_not Access.new(members(:pats_agent), client_view: @alpha.id).client_view?(@alpha)
  end

  test "a team member switches to the client view, sees what a client sees, changes nothing, and switches back" do
    sign_in_as members(:person)
    get project_path(@alpha)
    assert_select "button", text: "View as client"
    assert_select "#client-view-banner", count: 0

    post project_client_view_path(@alpha)
    assert_redirected_to project_path(@alpha)
    follow_redirect!
    assert_select "#client-view-banner", /as a client would see it/
    assert_select "#client-banner"
    assert_select "##{ActionView::RecordIdentifier.dom_id(@shown, :client)}"
    assert_select "##{ActionView::RecordIdentifier.dom_id(@hidden, :client)}", count: 0
    assert_select "a", text: "Edit", count: 0

    get project_card_path(@alpha, @shown)
    assert_response :success
    assert_select "#client-view-banner"
    assert_select "form[action='#{project_card_comments_path(@alpha, @shown)}']", count: 0
    get project_card_path(@alpha, @hidden)
    assert_response :not_found
    get project_boards_path(@alpha)
    assert_response :not_found

    # Docs & Files is the client's flat list of what is shared with them.
    notes(:decisions).update!(visible_to_clients: true)
    get project_vault_path(@alpha)
    assert_response :success
    assert_select "main a", text: "Decisions"
    assert_select "main a", text: "Spec", count: 0
    assert_select "#client-view-banner"

    # A write is refused even when posted by hand.
    assert_no_difference("Comment.count") do
      post project_card_comments_path(@alpha, @shown), params: { comment: { body: "<p>From the view</p>" } }
    end
    assert_redirected_to project_path(@alpha)

    # Other projects are as before.
    get project_path(projects(:archived))
    assert_select "#client-banner", count: 0

    delete project_client_view_path(@alpha)
    assert_redirected_to project_path(@alpha)
    follow_redirect!
    assert_select "#client-view-banner", count: 0
    assert_select "#client-banner", count: 0
    get project_boards_path(@alpha)
    assert_response :success
  end

  test "the owner can view as a client too, and a client cannot switch it on" do
    sign_in_as members(:owner)
    post project_client_view_path(@alpha)
    get project_card_path(@alpha, @hidden)
    assert_response :not_found
    delete project_client_view_path(@alpha)

    sign_in_as @clara
    post project_client_view_path(@alpha)
    assert_response :not_found
  end

  test "the menu offers it only on a project with clients" do
    sign_in_as members(:other)
    get project_path(projects(:beta))
    assert_select "button", text: "View as client", count: 0
  end

  test "a client view switched on by one person does nothing for the next to sign in on the browser" do
    sign_in_as members(:person)
    post project_client_view_path(@alpha)
    sign_in_as members(:teammate)
    get project_boards_path(@alpha)
    assert_response :success
    assert_select "#client-view-banner", count: 0
  end
  test "each page a client can open links to the same things for a client and in a client view" do
    notes(:decisions).update!(visible_to_clients: true)
    messages(:kickoff).update!(visible_to_clients: true)
    todo_lists(:punch).update!(visible_to_clients: true)
    pages = [ project_path(@alpha), project_card_path(@alpha, @shown), project_messages_path(@alpha),
              project_message_path(@alpha, messages(:kickoff)),
              project_note_path(@alpha, notes(:decisions)), project_vault_path(@alpha),
              project_todo_list_path(@alpha, todo_lists(:punch)) ]

    links = ->(path) do
      get path
      assert_response :success, path
      css_select("main a[href]").map { |a| a["href"] }.reject { |href| href.start_with?("#") }.sort
    end

    sign_in_as @clara
    as_client = pages.to_h { |path| [ path, links.(path) ] }

    sign_in_as members(:person)
    post project_client_view_path(@alpha)
    pages.each do |path|
      seen = links.(path) - [ project_path(@alpha) ]
      assert_equal as_client[path] - [ project_path(@alpha) ], seen, "#{path} differs from a client's"
    end
  end
  test "in a client view an agent's work cannot be cancelled or started, nor a personal note copied in" do
    work = WorkRequest.create!(agent: members(:pats_agent), requested_by: members(:person), project: @alpha, item: @shown,
      title: @shown.title, description: "do it", path: project_card_path(@alpha, @shown))
    note = members(:person).personal_notes.create!(title: "Mine", body: "Private")
    sign_in_as members(:person)
    post project_client_view_path(@alpha)

    post work_request_cancellation_path(work)
    assert_equal "queued", work.reload.status
    post work_requests_path, params: { item_type: "card", item_id: @shown.id, agent_id: members(:pats_agent).id }
    assert_equal 1, WorkRequest.where(item: @shown).count
    assert_no_difference("Note.count") { post promote_personal_note_path(note), params: { as: "note", project_id: @alpha.id } }

    delete project_client_view_path(@alpha)
    post work_request_cancellation_path(work)
    assert_equal "cancelled", work.reload.status
  end

  test "a client view needs a project with clients, and ends at sign-out" do
    sign_in_as members(:other)
    post project_client_view_path(projects(:beta))
    assert_response :not_found

    sign_in_as members(:person)
    post project_client_view_path(@alpha)
    get project_path(@alpha)
    assert_select "#client-view-banner"
    delete session_path
    sign_in_as members(:person)
    get project_path(@alpha)
    assert_select "#client-view-banner", count: 0
  end
end
