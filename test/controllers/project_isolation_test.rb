require "test_helper"

# A member who is not on a project cannot see or reach it by any route. This
# walks every route that names a project, including those added by later
# milestones under /projects/:project_id, so a new route is covered by default.
class ProjectIsolationTest < ActionDispatch::IntegrationTest
  def project_routes
    Rails.application.routes.routes.select do |route|
      names = route.path.required_names
      route.verb.present? &&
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
end
