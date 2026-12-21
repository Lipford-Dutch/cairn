require "test_helper"

class ViewsAndTemplatesControllerTest < ActionDispatch::IntegrationTest
  include ActionView::RecordIdentifier

  setup do
    @project = projects(:alpha)
    @board = boards(:alpha_board)
    @pat = members(:person)
    sign_in_as @pat
  end

  # Board views

  test "the board shows its view toggle with Board current by default" do
    get project_board_path(@project, @board)
    assert_select ".board-views a", 3
    assert_select ".board-views a[aria-current=page]", "Board"
    assert_select ".board"
  end

  test "the table view lists active cards with a column select" do
    get project_board_path(@project, @board, view: "table")
    assert_response :success
    assert_select ".board-views a[aria-current=page]", "Table"
    assert_select "#board-table th", 8
    assert_select "#board-table tbody tr", 3
    assert_select "##{dom_id(cards(:frame_walls), :row)} select[name='placement[column_id]']"
    assert_select "##{dom_id(cards(:frame_walls), :row)} td", /1 of 3/
    assert_select "#board-table", text: /Old permit/, count: 0
    assert_select ".board", count: 0
  end

  test "moving a card from the table returns to the table" do
    patch project_card_placement_path(@project, cards(:frame_walls)),
      params: { placement: { column_id: columns(:alpha_done).id }, return_to: "table" }
    assert_redirected_to project_board_path(@project, @board, view: "table")
    assert_equal columns(:alpha_done), cards(:frame_walls).reload.column
  end

  test "the calendar view shows the board's due-dated cards only" do
    other = Board.start(project: @project, by: @pat, name: "Other")
    other.add_column(by: @pat, name: "Extra")
    other.columns.first.add_card(by: @pat, title: "Elsewhere").update!(due_on: 2.days.from_now.to_date)

    get project_board_path(@project, @board, view: "calendar")
    assert_response :success
    assert_select ".board-views a[aria-current=page]", "Calendar"
    assert_select ".calendar-grid .calendar-entry", text: /Pour the footing/
    assert_select ".calendar-grid", text: /Elsewhere/, count: 0
    assert_select ".calendar-cell__add", count: 0
  end

  # Hill chart

  test "the hill chart shows lists and boards and moves a point" do
    get project_hill_chart_path(@project)
    assert_response :success
    assert_select "svg.hill-chart__svg"
    assert_select ".hill-chart__point", minimum: 2
    assert_select "input[type=range][name=position]", minimum: 2

    patch project_hill_chart_path(@project), params: { trackable: "board-#{@board.id}", position: 40 }
    assert_redirected_to project_hill_chart_path(@project)
    patch project_hill_chart_path(@project), params: { trackable: "board-#{@board.id}", position: 80 }, as: :json
    assert_response :success
    assert_equal({ "position" => 80, "previous_position" => 40 }, response.parsed_body)

    get project_hill_chart_path(@project)
    assert_select ".hill-chart__ghost", 1
    assert_select ".hill-chart__delta", 1
  end

  test "the hill chart is linked from the overview, boards and to-dos" do
    [ project_path(@project), project_boards_path(@project), project_todo_lists_path(@project) ].each do |path|
      get path
      assert_select "a[href='#{project_hill_chart_path(@project)}']", { minimum: 1 }, path
    end
  end

  test "an archived project's hill chart is read-only" do
    get project_hill_chart_path(projects(:archived))
    assert_select "input[type=range][disabled]", minimum: 1
    patch project_hill_chart_path(projects(:archived)), params: { trackable: "board-#{boards(:archived_board).id}", position: 40 }
    assert_response :forbidden
  end

  # Markdown export

  test "a card, note, message or to-do downloads as Markdown" do
    { "cards" => cards(:frame_walls), "notes" => notes(:spec), "messages" => messages(:kickoff), "todos" => todos(:nails) }.each do |kind, item|
      get project_markdown_export_path(@project, kind, item, format: :md)
      assert_response :success
      assert_equal "text/markdown", response.media_type
      assert_match(/attachment; filename="#{item.title.parameterize}\.md"/, response.headers["Content-Disposition"])
      assert response.body.start_with?("# #{item.title}")
    end
  end

  test "the export is in the ••• menu of cards, notes and messages" do
    [ project_card_path(@project, cards(:frame_walls)), project_note_path(@project, notes(:spec)), project_message_path(@project, messages(:kickoff)) ].each do |path|
      get path
      assert_select ".menu__items a", { text: "Export .md" }, path
    end
  end

  test "someone else's draft cannot be exported, and an unknown kind is not found" do
    sign_in_as members(:teammate)
    get project_markdown_export_path(@project, "notes", notes(:pats_draft_note), format: :md)
    assert_response :not_found
    get project_markdown_export_path(@project, "projects", @project, format: :md)
    assert_response :not_found
  end

  # Backlinks

  test "referenced by lists items linking here" do
    Message.write(project: @project, by: @pat, title: "Framing update", body: "<p>On [[Frame the walls]]</p>")
    get project_card_path(@project, cards(:frame_walls))
    assert_select "#backlinks a", "Framing update"
  end

  # Templates and tools

  test "save as template and start from it" do
    post project_template_path(@project)
    assert_redirected_to project_path(@project)
    assert @project.reload.template?

    get new_project_path
    assert_select "select#template_id option", text: "Alpha Build"

    assert_difference -> { Project.count } do
      post projects_path, params: { template_id: @project.id, project: { name: "From template" } }
    end
    project = Project.last
    assert_equal "From template", project.name
    assert Board.exists?(project: project, name: "Build Board")

    delete project_template_path(@project)
    assert_not @project.reload.template?
  end

  test "a project that is not a visible template cannot be started from" do
    projects(:beta).update!(template: true)
    assert_no_difference -> { Project.count } do
      post projects_path, params: { template_id: projects(:beta).id, project: { name: "Sneaky" } }
    end
    assert_response :not_found
  end

  test "turning tools off hides their tabs and overview sections; their pages still answer" do
    get edit_project_path(@project)
    assert_select "#project-tools input[type=checkbox][checked]", Project::TOOLS.size

    assert_select "#project-tools input[value=notes]", count: 0
    patch project_path(@project), params: { project: { name: @project.name, enabled_tools: [ "", "notes", "boards" ] } }
    assert_redirected_to project_path(@project)
    assert_equal %w[ boards vault ], @project.reload.enabled_tools

    get project_path(@project)
    tools = css_select(".project-tools-menu__item .project-tools-menu__label").map { |item| item.text.squish }
    assert_equal [ "Overview", "Boards", "Docs & Files", "Hill chart", "Activity", "People" ], tools
    assert_select "#project-todo_lists", count: 0
    assert_select "#project-boards"

    get project_todo_lists_path(@project)
    assert_response :success

    patch project_path(@project), params: { project: { name: @project.name, enabled_tools: [ "" ] + Project::TOOLS } }
    assert_nil @project.reload.enabled_tools
  end

  test "saving the name alone leaves the tools as they were" do
    @project.update!(enabled_tools: %w[ boards ])
    patch project_path(@project), params: { project: { name: "Renamed" } }
    assert_equal %w[ boards ], @project.reload.enabled_tools
  end
end
