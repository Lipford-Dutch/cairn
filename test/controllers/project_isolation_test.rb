require "test_helper"

# A member who is not on a project cannot see or reach it by any route. This
# walks every route that names a project, including those added by later
# milestones under /projects/:project_id, so a new route is covered by default.
class ProjectIsolationTest < ActionDispatch::IntegrationTest
  # Public endpoints that name a project but use no session: GitHub's webhook
  # (v0.4) proves itself by a signature with the project's secret instead, and
  # answers 401 to anyone without it (tested below and in
  # test/integration/integrations_security_test.rb).
  PUBLIC = [ "/webhooks/github/:project_id(.:format)" ].freeze

  def project_routes
    Rails.application.routes.routes.select do |route|
      names = route.path.required_names
      path = route.path.spec.to_s
      route.verb.present? && !path.start_with?("/api/") && !PUBLIC.include?(path) &&
        (names.include?("project_id") || (route.defaults[:controller] == "projects" && names.include?("id")))
    end
  end

  # Fills a route's path: the project for its project parameter, a record in
  # that project (here a membership) for any other id.
  def path_for(route, project)
    project_param = route.path.required_names.include?("project_id") ? "project_id" : "id"
    route.path.spec.to_s.sub("(.:format)", "").gsub(/:(\w+)/) do
      $1 == project_param ? project.id.to_s : project.memberships.first.id.to_s
    end
  end

  def snapshot(project)
    [ project.reload.attributes, project.memberships.map(&:attributes), project.pins.map(&:attributes) ]
  end

  test "there are project routes to check" do
    assert_operator project_routes.size, :>=, 9
  end

  test "a member not on a project gets not found from every route that names it, and changes nothing" do
    project = projects(:beta)
    before = snapshot(project)
    sign_in_as members(:person)

    project_routes.each do |route|
      path = path_for(route, project)
      process route.verb.downcase.to_sym, path, params: { project: { name: "Taken" }, membership: { member_id: members(:person).id } }
      assert_response :not_found, "#{route.verb} #{path} answered #{response.status}"
    end
    assert_equal before, snapshot(project)
  end

  test "without a session every project route leads to sign-in" do
    project = projects(:beta)
    project_routes.each do |route|
      process route.verb.downcase.to_sym, path_for(route, project)
      assert_redirected_to new_session_path, "#{route.verb} #{route.path.spec} did not ask for sign-in"
    end
  end

  test "the public GitHub webhook refuses anyone without the project's signature, signed in or not" do
    project = projects(:beta)
    project.update!(github_webhook_secret: "s3cret")
    post github_webhook_path(project), params: { action: "closed" }.to_json, headers: { "Content-Type" => "application/json" }
    assert_response :unauthorized
    sign_in_as members(:person)
    post github_webhook_path(project), params: { action: "closed" }.to_json, headers: { "Content-Type" => "application/json" }
    assert_response :unauthorized
  end

  test "a removed member reaches nothing, though still on the project" do
    project = projects(:alpha)
    session = members(:removed).sessions.create!
    cookie_jar = ActionDispatch::TestRequest.create.cookie_jar
    cookie_jar.signed[:cairn_session_id] = session.cookie_value
    cookies["cairn_session_id"] = cookie_jar[:cairn_session_id]

    get project_path(project)
    assert_response :not_found
  end

  test "Docs & Files routes are walked like every other project route" do
    paths = project_routes.map { |route| route.path.spec.to_s }
    [ "/projects/:project_id/docs", "/projects/:project_id/docs/folders/:id", "/projects/:project_id/docs/files/:id",
      "/projects/:project_id/docs/links/:id", "/projects/:project_id/notes/:note_id/revisions/:id/restore" ].each do |path|
      assert paths.any? { |spec| spec.start_with?(path) }, path
    end
  end

  test "another project's folders, files, links and history are not found through a project you are on" do
    beta = projects(:beta)
    quinn = members(:other)
    folder = Folder.make(project: beta, by: quinn, name: "Secret plans")
    file = ProjectFile.upload(project: beta, by: quinn, files: [ Rack::Test::UploadedFile.new(file_fixture("photo.png"), "image/png") ]).first
    link = ProjectLink.add(project: beta, by: quinn, url: "https://example.com/secret")
    note = Note.write(project: beta, by: quinn, title: "Secret note", body: "<p>v1</p>")
    note.revise(by: quinn, body: "<p>v2</p>")
    alpha = projects(:alpha)
    sign_in_as members(:person)

    [ project_folder_path(alpha, folder), project_project_file_path(alpha, file), project_project_link_path(alpha, link),
      project_note_revisions_path(alpha, note), project_note_revision_path(alpha, note, note.revisions.first),
      rails_service_blob_path(file.file.blob.signed_id, file.filename) ].each do |path|
      get path
      assert_response :not_found, path
    end
    patch project_vault_move_path(alpha), params: { item: "file-#{file.id}", to: "" }
    assert_response :not_found
    patch project_vault_move_path(alpha), params: { folder: folder.id, to: "" }
    assert_response :not_found
    patch project_vault_order_path(alpha), params: { keys: [ "link-#{link.id}" ] }, as: :json
    assert_response :forbidden
    post project_project_file_comments_path(alpha, file), params: { comment: { body: "<p>Hi</p>" } }
    assert_response :not_found
    post project_project_link_reaction_path(alpha, link), params: { emoji: "👍" }
    assert_response :not_found
    post bookmarks_path, params: { bookmarkable_type: "ProjectFile", bookmarkable_id: file.id }
    assert_response :not_found
    assert_equal [ beta.id ], [ folder.reload.project_id, file.reload.project_id, link.reload.project_id ].uniq
    assert_equal 0, file.comments.count + link.reactions.count
  end

  test "the projects list and archived list never show a project you are not on" do
    sign_in_as members(:person)
    [ projects_path, archived_projects_path ].each do |path|
      get path
      assert_no_match(/Beta Secret/, response.body, path)
    end
  end

  # v0.3: moving or duplicating needs change on both sides. A project you are
  # not on is not found, and one you only see (archived) is refused.
  test "a card cannot be moved or duplicated into a project you are not on" do
    sign_in_as members(:person)
    card = cards(:frame_walls)
    %w[ move duplicate ].each do |mode|
      assert_no_difference -> { Card.count } do
        post project_card_transfer_path(projects(:alpha), card), params: { transfer: { mode: mode, column_id: columns(:beta_todo).id } }
      end
      assert_response :not_found
    end
    assert_equal boards(:alpha_board), card.reload.board
  end

  test "a card cannot be moved into an archived project you can only see" do
    sign_in_as members(:person)
    post project_card_transfer_path(projects(:alpha), cards(:frame_walls)), params: { transfer: { mode: "move", column_id: columns(:archived_todo).id } }
    assert_response :forbidden
    assert_equal boards(:alpha_board), cards(:frame_walls).reload.board
  end

  test "a card in a project you are not on cannot be pulled into yours" do
    sign_in_as members(:person)
    post project_card_transfer_path(projects(:alpha), cards(:beta_card)), params: { transfer: { mode: "move", column_id: columns(:alpha_todo).id } }
    assert_response :not_found
    post project_card_transfer_path(projects(:beta), cards(:beta_card)), params: { transfer: { mode: "move", column_id: columns(:alpha_todo).id } }
    assert_response :not_found
    assert_equal boards(:beta_board), cards(:beta_card).reload.board
  end

  test "a to-do cannot be moved or duplicated into a project you are not on" do
    sign_in_as members(:person)
    %w[ move duplicate ].each do |mode|
      assert_no_difference -> { Todo.count } do
        post project_todo_transfer_path(projects(:alpha), todos(:nails)), params: { transfer: { mode: mode, todo_list_id: todo_lists(:secret).id } }
      end
      assert_response :not_found
    end
    post project_todo_transfer_path(projects(:alpha), todos(:nails)), params: { transfer: { mode: "move", todo_list_id: todo_lists(:old).id } }
    assert_response :forbidden
    assert_equal todo_lists(:punch), todos(:nails).reload.todo_list
  end

  test "bulk changes never reach another project's cards or to-dos" do
    sign_in_as members(:person)
    post project_board_cards_bulk_path(projects(:alpha), boards(:alpha_board)), params: { card_ids: [ cards(:frame_walls).id, cards(:beta_card).id ], operation: "archive" }
    assert_response :not_found
    assert_not cards(:frame_walls).reload.archived?
    assert_not cards(:beta_card).reload.archived?

    post project_todo_list_todos_bulk_path(projects(:alpha), todo_lists(:punch)), params: { todo_ids: [ todos(:nails).id, todos(:hidden).id ], operation: "complete" }
    assert_response :not_found
    assert_not todos(:hidden).reload.completed?
  end

  # v0.4: the hill chart, Markdown export, templates and backlinks.
  test "the hill chart, export and template routes are walked like every other project route" do
    paths = project_routes.map { |route| route.path.spec.to_s }
    [ "/projects/:project_id/hill_chart", "/projects/:project_id/export/:kind/:id", "/projects/:project_id/template" ].each do |path|
      assert paths.any? { |spec| spec.start_with?(path) }, path
    end
  end

  test "another project's lists, boards and items are not reached through a project you are on" do
    alpha = projects(:alpha)
    sign_in_as members(:person)

    patch project_hill_chart_path(alpha), params: { trackable: "board-#{boards(:beta_board).id}", position: 60 }
    assert_response :not_found
    patch project_hill_chart_path(alpha), params: { trackable: "todo_list-#{todo_lists(:secret).id}", position: 60 }
    assert_response :not_found
    assert_equal 0, HillChartPoint.count

    get project_markdown_export_path(alpha, "cards", cards(:beta_card), format: :md)
    assert_response :not_found
    get project_markdown_export_path(alpha, "messages", messages(:beta_news), format: :md)
    assert_response :not_found
  end

  test "a draft's backlink never shows to anyone but its author" do
    pat = members(:person)
    draft = Note.write(project: projects(:alpha), by: pat, title: "Private thoughts", body: "<p>About [[Frame the walls]]</p>", draft: true)
    assert_equal [ cards(:frame_walls) ], draft.outgoing_item_links.map(&:target)

    sign_in_as members(:teammate)
    get project_card_path(projects(:alpha), cards(:frame_walls))
    assert_response :success
    assert_no_match(/Private thoughts/, response.body)

    sign_in_as members(:owner)
    get project_card_path(projects(:alpha), cards(:frame_walls))
    assert_no_match(/Private thoughts/, response.body)

    sign_in_as pat
    get project_card_path(projects(:alpha), cards(:frame_walls))
    assert_select "#backlinks a", "Private thoughts"
  end

  test "a backlink from another project is never made, so never shown" do
    quinn = members(:other)
    note = Note.write(project: projects(:beta), by: quinn, title: "Beta spy",
      body: %(<p>[[Frame the walls]] /projects/#{projects(:alpha).id}/cards/#{cards(:frame_walls).id}</p>))
    assert_empty note.outgoing_item_links
  end

  test "a template on a project you are not on cannot be started from" do
    projects(:beta).update!(template: true)
    sign_in_as members(:person)
    get new_project_path
    assert_no_match(/Beta Secret/, response.body)
    assert_no_difference -> { Project.count } do
      post projects_path, params: { template_id: projects(:beta).id, project: { name: "Copy" } }
    end
    assert_response :not_found
  end
end
