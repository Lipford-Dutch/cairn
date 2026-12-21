require "test_helper"

class ProjectsControllerTest < ActionDispatch::IntegrationTest
  include ActionView::RecordIdentifier

  test "the projects list is the home page, inside the layout" do
    sign_in_as members(:person)
    get root_path
    assert_response :success
    assert_select "a.skip-link[href='#main']"
    assert_select "main#main h1", "Projects"
    assert_select ".account-menu a", text: "Members", count: 0
    assert_select "nav.dock__nav a[href='#{projects_path}']", "Projects"
  end

  test "the owner's account menu links to members" do
    sign_in_as members(:owner)
    get root_path
    assert_select ".account-menu a[href='#{members_path}']", "Members"
  end

  test "the home page needs a session" do
    get root_path
    assert_redirected_to new_session_path
  end

  test "health check returns 200" do
    get rails_health_check_path
    assert_response :success
  end

  test "a member's list shows only their active projects" do
    sign_in_as members(:person)
    get projects_path
    assert_select "##{dom_id(projects(:alpha))}", /Alpha Build/
    assert_select "##{dom_id(projects(:beta))}", count: 0
    assert_select "##{dom_id(projects(:archived))}", count: 0
    assert_select "body", text: /Beta Secret/, count: 0
  end

  test "the owner's list shows every active project" do
    sign_in_as members(:owner)
    get projects_path
    assert_select "##{dom_id(projects(:alpha))}"
    assert_select "##{dom_id(projects(:beta))}"
    assert_select "##{dom_id(projects(:archived))}", count: 0
  end

  test "archived projects are listed separately" do
    sign_in_as members(:person)
    get archived_projects_path
    assert_select "#archived-projects ##{dom_id(projects(:archived))}"
    assert_select "##{dom_id(projects(:alpha))}", count: 0
  end

  test "pinned projects come first in their own list" do
    sign_in_as members(:person)
    post project_pin_path(projects(:alpha))
    get projects_path
    assert_select "#pinned-projects ##{dom_id(projects(:alpha))}"
    delete project_pin_path(projects(:alpha))
    get projects_path
    assert_select "#pinned-projects", count: 0
  end

  test "start a project" do
    sign_in_as members(:other)
    assert_difference("Project.count") do
      post projects_path, params: { project: { name: "Shed", description: "Out back" } }
    end
    project = Project.order(:id).last
    assert_redirected_to project_path(project)
    assert_equal [ members(:other) ], project.members
  end

  test "a bad name re-renders the form" do
    sign_in_as members(:other)
    assert_no_difference("Project.count") { post projects_path, params: { project: { name: " " } } }
    assert_response :unprocessable_entity
    assert_select ".form-errors"
  end

  test "the project home has calm tool navigation, the visual tool gallery, activity and people" do
    sign_in_as members(:person)
    project = projects(:alpha)
    get project_path(project)
    assert_response :success
    assert_select "h1", "Alpha Build"
    assert_select "nav.project-nav a[aria-current=page]", "Overview"
    assert_select "nav.dock__nav a[aria-current=true]", "Projects"
    tools = css_select(".project-tools-menu__item .project-tools-menu__label").map { |item| item.text.squish }
    assert_equal [ "Overview", "Boards", "To-dos", "Docs & Files", "Messages", "Calendar", "Check-ins", "Hill chart", "Activity", "People" ], tools
    assert_select "nav.project-nav a[href=?]", project_vault_path(project), text: /Docs & Files/
    assert_select ".project-hub__gallery #project-boards h2", "Boards"
    assert_select ".project-hub__gallery #project-boards a.hub-card__title-link[href=?]", project_board_path(project, boards(:alpha_board))
    assert_select ".project-hub__gallery #project-boards a[href=?]", project_boards_path(project), text: "All boards"
    assert_select ".project-hub__gallery #project-todo_lists h2", "To-dos"
    assert_select ".project-hub__gallery #project-vault h2", "Docs & Files"
    assert_select ".project-hub__gallery #project-messages h2", "Message Board"
    assert_select ".project-hub__gallery #project-calendar h2", "Calendar"
    assert_select ".project-hub__gallery #project-check_ins h2", "Check-ins"
    assert_select ".project-hub__gallery #project-hill_chart h2", "Hill chart"
    assert_select ".project-hub__gallery #project-hill_chart svg.hub-hill__svg"
    assert_select ".project-hub__lower #project-activity h2", "Recent activity"
    assert_select ".project-hub__lower #project-people", /Pat Person/
    assert_select ".panel", count: 0
  end

  test "boards card links to the boards index when a project has multiple boards" do
    sign_in_as members(:person)
    project = projects(:alpha)
    Board.start(project: project, by: members(:person), name: "Second Board")
    get project_path(project)
    assert_response :success
    assert_select "#project-boards a.hub-card__title-link[href=?]", project_boards_path(project)
    assert_select "#project-boards a", text: "All boards", count: 0
  end

  test "each tool page is its own page, with its tool current in the Tools menu" do
    sign_in_as members(:person)
    project = projects(:alpha)
    { "Boards" => project_boards_path(project), "To-dos" => project_todo_lists_path(project),
      "Messages" => project_messages_path(project), "Docs & Files" => project_vault_path(project),
      "Calendar" => project_calendar_path(project), "Check-ins" => project_check_ins_path(project),
      "Hill chart" => project_hill_chart_path(project),
      "Activity" => project_activity_path(project), "People" => project_people_path(project) }.each do |tool, path|
      get path
      assert_response :success
      # D4, D5: one frame. Projects › the project, the tool's own h1, one Tools menu.
      assert_select "h1", tool
      assert_select "nav.breadcrumb li", 2
      assert_select "nav.breadcrumb a[href=?]", project_path(project), text: "Alpha Build"
      assert_select ".page-heading__actions #project-tools-menu", 1
      assert_select "nav.project-nav a[aria-current=page]", /\A#{Regexp.escape(tool)}/
      assert_select ".project-tools-menu__count", 0
    end

    # The old /notes address lands on the docs in Docs & Files.
    get project_notes_path(project)
    assert_redirected_to project_vault_path(project, type: "docs")
    follow_redirect!
    assert_response :success
    assert_select "nav.project-nav a[aria-current=page]", /Docs & Files/
  end

  test "the People tab lists the members and adds one" do
    sign_in_as members(:person)
    get project_people_path(projects(:alpha))
    assert_select "#project-members ##{dom_id(memberships(:pat_on_alpha))}", /Pat Person/
    assert_select "#project-members select option", text: "Quinn Other"
  end

  test "rename and describe" do
    sign_in_as members(:person)
    get edit_project_path(projects(:alpha))
    assert_response :success
    patch project_path(projects(:alpha)), params: { project: { name: "Alpha Renamed", description: "" } }
    assert_redirected_to project_path(projects(:alpha))
    assert_equal "Alpha Renamed", projects(:alpha).reload.name
    assert_nil projects(:alpha).description
  end

  test "archive, then restore" do
    sign_in_as members(:person)
    post project_archive_path(projects(:alpha))
    assert_redirected_to project_path(projects(:alpha))
    assert projects(:alpha).reload.archived?

    delete project_archive_path(projects(:alpha))
    assert_not projects(:alpha).reload.archived?
  end

  test "an archived project is read-only by every route" do
    project = projects(:archived)
    sign_in_as members(:person)

    get project_path(project)
    assert_response :success
    assert_select "#archived-notice"
    assert_select "a", text: "Edit", count: 0
    assert_select "button", text: "Restore"
    get project_people_path(project)
    assert_select "#project-members"
    assert_select "#project-members form", count: 0

    get edit_project_path(project)
    assert_response :forbidden
    patch project_path(project), params: { project: { name: "Changed" } }
    assert_response :forbidden
    post project_archive_path(project)
    assert_response :forbidden
    post project_memberships_path(project), params: { membership: { member_id: members(:other).id } }
    assert_response :forbidden
    delete project_membership_path(project, memberships(:pat_on_archived))
    assert_response :forbidden

    assert_equal "Old Job", project.reload.name
    assert_equal [ members(:person) ], project.members
  end

  test "add and remove a member" do
    sign_in_as members(:person)
    post project_memberships_path(projects(:alpha)), params: { membership: { member_id: members(:other).id } }
    assert_redirected_to project_people_path(projects(:alpha))
    assert_includes projects(:alpha).members, members(:other)

    membership = projects(:alpha).memberships.find_by!(member: members(:other))
    delete project_membership_path(projects(:alpha), membership)
    assert_not_includes projects(:alpha).reload.members, members(:other)
  end

  test "removed members cannot be added" do
    sign_in_as members(:other)
    post project_memberships_path(projects(:beta)), params: { membership: { member_id: members(:removed).id } }
    assert_response :not_found
    assert_not_includes projects(:beta).members, members(:removed)
  end

  test "removing yourself leads back to the list" do
    sign_in_as members(:other)
    delete project_membership_path(projects(:beta), memberships(:quinn_on_beta))
    assert_redirected_to projects_path
    get project_path(projects(:beta))
    assert_response :not_found
  end

  test "the owner reaches a project without being on it" do
    sign_in_as members(:owner)
    get project_path(projects(:beta))
    assert_response :success
    assert_select "#project-people", /Quinn Other/
  end

  test "a client on a template project is not offered it and cannot start from it" do
    alpha = projects(:alpha)
    alpha.mark_as_template(by: members(:person))
    alpha.memberships.create!(member: members(:other), role: "client")

    sign_in_as members(:other)
    get new_project_path
    assert_response :success
    assert_no_match "Alpha Build", response.body
    assert_no_difference -> { Project.count } do
      post projects_path, params: { project: { name: "Mine now" }, template_id: alpha.id }
    end
    assert_response :not_found

    sign_in_as members(:person)
    get new_project_path
    assert_match "Alpha Build", response.body
  end
end
