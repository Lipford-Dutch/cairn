require "test_helper"

# A client on a project, through the web (v0.4): every team page under the
# project is not found, items not shown to clients are not found, and what is
# shown can be read and commented on.
class ClientAccessPagesTest < ActionDispatch::IntegrationTest
  setup do
    @alpha = projects(:alpha)
    @quinn = members(:other)
    @alpha.memberships.create!(member: @quinn, role: "client")
    @shown = cards(:frame_walls).tap { |card| card.update!(visible_to_clients: true) }
    messages(:kickoff).update!(visible_to_clients: true)
    sign_in_as @quinn
  end

  test "the project page shows a client only what is shown to them" do
    get project_path(@alpha)
    assert_response :success
    assert_select "#client-banner"
    assert_match "Frame the walls", response.body
    assert_match "Kickoff", response.body
    assert_no_match "Hang the doors", response.body
    assert_no_match "Site rules", response.body
    assert_no_match "Build Board", response.body
    assert_no_match "Punch list", response.body
    assert_select "nav.project-nav a", count: 3
  end

  test "items not shown to clients, and drafts, are not found" do
    [ project_card_path(@alpha, cards(:hang_doors)), project_message_path(@alpha, messages(:rules)),
      project_message_path(@alpha, messages(:pats_draft)), project_note_path(@alpha, notes(:spec)),
      project_todo_list_path(@alpha, todo_lists(:punch)), project_todo_path(@alpha, todos(:nails)) ].each do |path|
      get path
      assert_response :not_found, path
    end
  end

  test "team pages under the project are not found for a client" do
    [ project_boards_path(@alpha), project_board_path(@alpha, boards(:alpha_board)), project_todo_lists_path(@alpha),
      project_people_path(@alpha), project_activity_path(@alpha), project_calendar_path(@alpha),
      project_check_ins_path(@alpha), project_webhooks_path(@alpha), edit_project_card_path(@alpha, @shown),
      new_project_message_path(@alpha), edit_project_path(@alpha) ].each do |path|
      get path
      assert_response :not_found, path
    end
  end

  test "Docs & Files shows a client only the docs, files and links shown to them" do
    notes(:decisions).update!(visible_to_clients: true)
    get project_vault_path(@alpha)
    assert_response :success
    assert_match "Decisions", response.body
    assert_no_match "Spec", response.body
    assert_select "a[href=?]", project_vault_order_path(@alpha), count: 0
  end

  test "a client cannot change anything, make links or manage people" do
    assert_no_difference -> { ShareLink.count } do
      post project_share_links_path(@alpha), params: { shareable_type: "Card", shareable_id: @shown.id }
      assert_response :not_found
    end
    patch project_client_visibility_path(@alpha), params: { item_type: "Card", item_id: cards(:hang_doors).id, visible: true }
    assert_response :not_found
    assert_not cards(:hang_doors).reload.visible_to_clients?
    post project_memberships_path(@alpha), params: { membership: { member_id: members(:owner).id } }
    assert_response :not_found
    patch project_card_path(@alpha, @shown), params: { card: { title: "Renamed" } }
    assert_response :not_found
    assert_equal "Frame the walls", @shown.reload.title
  end

  test "a client reads a shown card without agent work or sharing, and comments on it" do
    get project_card_path(@alpha, @shown)
    assert_response :success
    assert_select "#share-links", count: 0
    assert_select "#github-links", count: 0
    assert_select "#agent-work", count: 0

    assert_difference -> { @shown.comments.count } do
      post project_card_comments_path(@alpha, @shown), params: { comment: { body: "<p>Thanks!</p>" } }
    end
    assert_redirected_to %r{/cards/#{@shown.id}}
  end

  test "a client cannot comment on a hidden item: not found" do
    assert_no_difference -> { Comment.count } do
      post project_card_comments_path(@alpha, cards(:hang_doors)), params: { comment: { body: "<p>Peek</p>" } }
    end
    assert_response :not_found
  end

  test "a file in a hidden item is not found for a client" do
    blob = upload_file("photo.png", by: members(:person))
    cards(:hang_doors).revise(by: members(:person), description: "<p>Plan</p>#{embed(blob)}")
    get file_url(blob)
    assert_response :not_found
  end

  test "the messages tab lists only messages shown to the client" do
    get project_messages_path(@alpha)
    assert_response :success
    assert_match "Kickoff", response.body
    assert_no_match "Site rules", response.body
  end

  test "a team member makes someone a client and shows items to clients" do
    sign_in_as members(:person)
    membership = @alpha.memberships.find_by(member: members(:teammate))
    patch project_membership_role_path(@alpha, membership), params: { membership: { role: "client" } }
    assert membership.reload.client?
    patch project_client_visibility_path(@alpha), params: { item_type: "Card", item_id: cards(:hang_doors).id, visible: "true" }
    assert cards(:hang_doors).reload.visible_to_clients?
    get project_card_path(@alpha, cards(:hang_doors))
    assert_select "#share-links button[role=switch][aria-checked=true]"
  end

  test "a client sees and downloads only Vault files and links marked visible to clients" do
    file = ProjectFile.upload(project: @alpha, by: members(:person),
      files: [ fixture_file_upload("photo.png", "image/png") ]).first
    hidden_file = ProjectFile.upload(project: @alpha, by: members(:person),
      files: [ fixture_file_upload("notes.txt", "text/plain") ]).first
    hidden_file.revise(by: members(:person), title: "Secret Blueprint")
    link = ProjectLink.add(project: @alpha, by: members(:person), url: "https://example.com/deliverable", title: "Deliverable")
    hidden_link = ProjectLink.add(project: @alpha, by: members(:person), url: "https://example.com/internal", title: "Internal Doc")

    # Initially hidden from client.
    get project_project_file_path(@alpha, file)
    assert_response :not_found
    get file_url(file.file.blob)
    assert_response :not_found
    get project_project_link_path(@alpha, link)
    assert_response :not_found

    # Team member toggles visibility on file and link via ClientVisibilitiesController.
    sign_in_as members(:person)
    patch project_client_visibility_path(@alpha), params: { item_type: "ProjectFile", item_id: file.id, visible: "true" }
    assert file.reload.visible_to_clients?
    patch project_client_visibility_path(@alpha), params: { item_type: "ProjectLink", item_id: link.id, visible: "true" }
    assert link.reload.visible_to_clients?

    # Client now sees them on Client Overview, can open detail pages and download the shared file,
    # while hidden file and link remain 404.
    sign_in_as @quinn
    get project_path(@alpha)
    assert_response :success
    assert_select "#client-vault"
    assert_match file.title, response.body
    assert_match link.title, response.body
    assert_no_match hidden_file.title, response.body
    assert_no_match hidden_link.title, response.body

    get project_project_file_path(@alpha, file)
    assert_response :success
    get file_url(file.file.blob)
    assert_response :success
    get project_project_link_path(@alpha, link)
    assert_response :success

    get project_project_file_path(@alpha, hidden_file)
    assert_response :not_found
    get file_url(hidden_file.file.blob)
    assert_response :not_found
    get project_project_link_path(@alpha, hidden_link)
    assert_response :not_found
  end
end
