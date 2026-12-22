require "test_helper"

# The consistency pass over the shell, the page frame, forms and the Project
# Hub (2026-12-21 review: D4, D5, D6, D10, D11, D13, D15, D18, B44, B45).
class ShellConsistencyTest < ActionDispatch::IntegrationTest
  include ActionView::RecordIdentifier

  setup do
    @pat = members(:person)
    @alpha = projects(:alpha)
  end

  test "D4, D5: every project page has the same frame: Projects › project, its own h1, one Tools menu" do
    sign_in_as @pat
    pages = {
      project_card_path(@alpha, cards(:frame_walls)) => cards(:frame_walls).title,
      project_todo_list_path(@alpha, todo_lists(:punch)) => todo_lists(:punch).name,
      project_labels_path(@alpha) => "Labels",
      project_trash_path(@alpha) => "Trash",
      new_project_message_path(@alpha) => "New message",
      project_webhooks_path(@alpha) => "Integrations"
    }
    pages.each do |path, title|
      get path
      assert_response :success
      assert_select "nav.breadcrumb li:first-child a[href=?]", projects_path, { text: "Projects" }, path
      assert_select "nav.breadcrumb a[href=?]", project_path(@alpha), { text: "Alpha Build" }, path
      assert_select ".page-heading h1", title
      assert_select ".page-heading__actions #project-tools-menu", 1
      assert_select "body.page--project", 1, "#{path} lines its content up with the header"
    end
  end

  test "D15: a client's project page has the team's frame, with no tabs" do
    clara = Member.create!(name: "Clara Client", email_address: "clara@example.com", password: "password123")
    @alpha.memberships.create!(member: clara, role: "client")
    sign_in_as clara
    get project_path(@alpha)
    assert_response :success
    assert_select ".page-heading h1", "Alpha Build"
    assert_select "nav.breadcrumb a[href=?]", projects_path
    assert_select ".project-nav__client-links, .project-nav__link", 0
    labels = css_select("#project-tools-menu .project-tools-menu__label").map { |item| item.text.squish }
    assert_equal [ "Overview", "Messages", "Docs & Files" ], labels
  end

  test "D6: a new project starts with Boards, To-dos and Docs & Files; old projects keep theirs" do
    project = Project.start(by: @pat, name: "Fresh")
    assert_equal %w[ boards todos vault ], project.reload.enabled_tools
    assert_not project.tool_enabled?(:messages)
    assert_nil @alpha.enabled_tools, "a project made before keeps every tool"

    sign_in_as @pat
    get project_path(project)
    assert_response :success
    assert_select ".project-hub__gallery", 0, "no empty cards"
    assert_select "#project-start a", 3
    assert_select "#project-start a[href=?]", new_project_board_path(project), text: "New board"
    assert_select "#project-start a[href=?]", new_project_todo_list_path(project), text: "New to-do list"
    assert_select "#project-start a[href=?]", new_project_note_path(project), text: "New doc"

    Board.start(project: project, by: @pat, name: "Launch")
    get project_path(project)
    assert_select ".project-hub__gallery #project-boards"
    assert_select "#project-start a", 2
    assert_select "#project-start a", text: "New board", count: 0
  end

  test "D10: page forms say Create, Post or Save, with Cancel beside the button" do
    sign_in_as @pat
    {
      new_project_board_path(@alpha) => [ "Create board", project_boards_path(@alpha) ],
      new_project_todo_list_path(@alpha) => [ "Create list", project_todo_lists_path(@alpha) ],
      new_project_path => [ "Create project", projects_path ],
      new_project_milestone_path(@alpha) => [ "Create milestone", project_milestones_path(@alpha) ],
      new_project_folder_path(@alpha) => [ "Create folder", project_vault_path(@alpha) ],
      new_project_project_link_path(@alpha) => [ "Create link", project_vault_path(@alpha) ],
      edit_project_path(@alpha) => [ "Save", project_path(@alpha) ],
      edit_project_board_path(@alpha, boards(:alpha_board)) => [ "Save", project_board_path(@alpha, boards(:alpha_board)) ],
      edit_project_card_path(@alpha, cards(:frame_walls)) => [ "Save", project_card_path(@alpha, cards(:frame_walls)) ]
    }.each do |path, (word, back)|
      get path
      assert_response :success
      assert_select ".form-actions input[type=submit][value=?]", word, 1, path
      assert_select ".form-actions a.button[href=?]", back, { text: "Cancel" }, path
    end

    get new_project_message_path(@alpha)
    assert_select ".writing-form input[type=submit][value=Post]"
    assert_select ".writing-form a.button[href=?]", project_messages_path(@alpha), text: "Cancel"
    get new_project_note_path(@alpha)
    assert_select ".writing-form input[type=submit][value=?]", "Create doc"
  end

  test "D11: the profile has no Theme switcher; the account menu and the top bar keep it" do
    sign_in_as @pat
    get profile_path
    assert_response :success
    assert_select "#theme-heading, .profile-theme", 0
    assert_select "#account-menu [data-theme-mode=dark]", 1
    assert_select "header button.theme-toggle", 1
    assert_select "main a[href=?]", notification_settings_path, text: "Notifications"
  end

  test "D13: the home list leaves out counts that are zero and shows the last activity" do
    sign_in_as @pat
    quiet = Project.start(by: @pat, name: "Quiet one")
    get projects_path
    assert_response :success
    assert_select "##{dom_id(quiet)} .project-item__stats" do |stats|
      assert_no_match(/\b0 /, stats.text)
    end
    assert_select "##{dom_id(quiet)} .project-item__activity time[datetime]"
    assert_select "##{dom_id(@alpha)} .project-item__stats", /\d+ cards?/
  end

  test "B44: a signed-in person who opens the sign-in page goes home" do
    sign_in_as @pat
    get new_session_path
    assert_redirected_to root_path
  end

  test "B45: not allowed is a page in the app's frame with a way back" do
    sign_in_as @pat
    get admin_path
    assert_response :forbidden
    assert_select "#not-allowed h1", "Not allowed"
    assert_select "#not-allowed a[href=?]", projects_path
    assert_select ".dock nav.dock__nav"

    get admin_path, as: :json
    assert_response :forbidden
    assert_equal "You are not allowed to do that.", response.body
  end

  test "a client-only account opening New project is refused at once, with the page" do
    clara = Member.create!(name: "Clara Client", email_address: "clara@example.com", password: "password123")
    @alpha.memberships.create!(member: clara, role: "client")
    sign_in_as clara
    get new_project_path
    assert_response :forbidden
    assert_select "#not-allowed"
    assert_select "form#new_project", 0
  end

  test "D18: Bookmarks says how to bookmark; the board's button reads Board settings" do
    sign_in_as @pat
    @pat.bookmarks.destroy_all
    get bookmarks_path
    assert_select "#bookmarks-empty", /ribbon/
    get project_board_path(@alpha, boards(:alpha_board))
    assert_select "a.button[href=?]", edit_project_board_path(@alpha, boards(:alpha_board)), text: "Board settings"
    assert_select "a.button", text: "Rename", count: 0
  end

  test "an edit made in the drawer's frame sets no notice for the board behind" do
    sign_in_as @pat
    card = cards(:frame_walls)
    patch project_card_path(@alpha, card), params: { card: { title: "Frame the walls" } },
      headers: { "Turbo-Frame" => "card_drawer" }
    assert_response :see_other
    assert_nil flash[:notice]
    get project_board_path(@alpha, card.board)
    assert_select ".flash", 0

    patch project_card_path(@alpha, card), params: { card: { title: "Frame all walls" } }
    assert_equal "Card saved.", flash[:notice]
  end

  test "nor does deleting a comment, removing a link, cancelling work or running it again there" do
    sign_in_as @pat
    card, drawer = cards(:frame_walls), { "Turbo-Frame" => "card_drawer" }
    request = assign_agent(card)
    comment = card.comment(by: @pat, body: "Mind the header")
    link = GithubLink.add(card: card, url: "https://github.com/Lipford-Dutch/cairn/pull/53", by: @pat)

    quiet = lambda do |&action|
      action.call
      assert_response :see_other
      assert_nil flash[:notice]
      assert_nil flash[:alert]
    end
    quiet.() { delete project_comment_path(@alpha, comment), headers: drawer }
    quiet.() { delete project_card_github_link_path(@alpha, card, link), headers: drawer }
    quiet.() { post work_request_cancellation_path(request), headers: drawer }
    quiet.() { post project_work_requests_rerun_path(@alpha), params: { item_type: "card", item_id: card.id, agent_id: request.agent_id }, headers: drawer }
  end

  test "the card and to-do list rails show one milestone control" do
    sign_in_as @pat
    milestone = @alpha.milestones.create!(name: "v0.5 Launch", created_by: @pat)
    card = cards(:frame_walls)
    card.update!(milestone: milestone)
    todo_lists(:punch).update!(milestone: milestone)

    get project_card_path(@alpha, card)
    assert_select "#card-milestone select option[selected]", "v0.5 Launch"
    assert_select "#card-milestone a", 0
    get project_todo_list_path(@alpha, todo_lists(:punch))
    assert_select "#todo-list-milestone select option[selected]", "v0.5 Launch"
    assert_select "#todo-list-milestone a", 0
  end
end
