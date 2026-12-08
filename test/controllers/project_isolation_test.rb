require "test_helper"

# A member who is not on a project cannot see or reach it by any route. This
# walks every route that names a project, including those added by later
# milestones under /projects/:project_id, so a new route is covered by default.
class ProjectIsolationTest < ActionDispatch::IntegrationTest
  def project_routes
    Rails.application.routes.routes.select do |route|
      names = route.path.required_names
      path = route.path.spec.to_s
      route.verb.present? && !path.start_with?("/api/") &&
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

  test "a removed member reaches nothing, though still on the project" do
    project = projects(:alpha)
    session = members(:removed).sessions.create!
    cookie_jar = ActionDispatch::TestRequest.create.cookie_jar
    cookie_jar.signed[:session_id] = session.id
    cookies["session_id"] = cookie_jar[:session_id]

    get project_path(project)
    assert_response :not_found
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
end
