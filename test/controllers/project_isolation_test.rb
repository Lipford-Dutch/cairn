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
end
