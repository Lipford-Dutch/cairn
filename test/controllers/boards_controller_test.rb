require "test_helper"

class BoardsControllerTest < ActionDispatch::IntegrationTest
  include ActionView::RecordIdentifier

  setup do
    @project = projects(:alpha)
    @board = boards(:alpha_board)
    sign_in_as members(:person)
  end

  test "the project home lists its boards" do
    get project_path(@project)
    assert_select "#project-boards a[href='#{project_board_path(@project, @board)}']", "Build Board"
    assert_select "#project-boards a", text: "New board"
  end

  test "start a board" do
    assert_difference("Board.count") do
      post project_boards_path(@project), params: { board: { name: "Punch list" } }
    end
    board = Board.last
    assert_redirected_to project_board_path(@project, board)
    assert_equal 3, board.columns.count
  end

  test "a bad name re-renders the form" do
    post project_boards_path(@project), params: { board: { name: "" } }
    assert_response :unprocessable_entity
  end

  test "the board shows columns in order, cards in order, and progress" do
    get project_board_path(@project, @board)
    assert_response :success
    assert_equal [ "To do", "Doing", "Done" ], css_select(".board-column h2").map(&:text)
    assert_equal [ "Frame the walls", "Hang the doors" ], css_select("##{dom_id(columns(:alpha_todo))} .card-tile__title").map(&:text)
    assert_select "##{dom_id(cards(:frame_walls))} .card-tile__progress", "1 of 3"
    assert_select "##{dom_id(cards(:pour_footing))} .card-tile__assignees", "Pat Person"
    assert_select "##{dom_id(cards(:old_permit))}", count: 0
    assert_select "#archived-cards", /Old permit/
    assert_select "turbo-cable-stream-source"
  end

  test "rename a board" do
    patch project_board_path(@project, @board), params: { board: { name: "Framing" } }
    assert_redirected_to project_board_path(@project, @board)
    assert_equal "Framing", @board.reload.name
  end

  test "add, rename, move and remove columns" do
    post project_board_columns_path(@project, @board), params: { column: { name: "Inspected" } }
    column = @board.columns.last
    assert_equal "Inspected", column.name

    patch project_column_path(@project, column), params: { column: { name: "Passed" } }
    assert_equal "Passed", column.reload.name

    patch project_column_position_path(@project, column), params: { position: 0 }
    assert_equal [ "Passed", "To do", "Doing", "Done" ], @board.columns.reload.pluck(:name)

    delete project_column_path(@project, column)
    assert_not Column.exists?(column.id)
  end

  test "removing a column with cards needs somewhere for them" do
    todo = columns(:alpha_todo)
    delete project_column_path(@project, todo)
    assert_redirected_to project_board_path(@project, @board)
    assert_equal "Say which column takes the cards.", flash[:alert]
    assert Column.exists?(todo.id)

    delete project_column_path(@project, todo), params: { cards_to: columns(:alpha_done).id }
    assert_not Column.exists?(todo.id)
    assert_equal columns(:alpha_done), cards(:frame_walls).reload.column
  end

  test "an archived project's board is read-only" do
    project = projects(:archived)
    board = boards(:archived_board)
    get project_board_path(project, board)
    assert_response :success
    assert_select "form[action='#{project_column_cards_path(project, columns(:archived_todo))}']", count: 0
    assert_select ".card-tile__handle", count: 0
    assert_select "[data-controller='board']", count: 0

    post project_column_cards_path(project, columns(:archived_todo)), params: { card: { title: "New" } }
    assert_response :forbidden
    patch project_card_placement_path(project, cards(:archived_card), format: :json),
      params: { placement: { column_id: columns(:archived_todo).id, position: 0 } }, as: :json
    assert_response :forbidden
    post project_step_completion_path(project, steps(:layout))
    assert_response :not_found # the step is in another project
  end

  test "a board with 500 cards loads without a query per card" do
    few = queries_for_board
    column = columns(:alpha_doing)
    now = Time.current
    Card.insert_all(500.times.map do |i|
      { board_id: @board.id, column_id: column.id, created_by_id: members(:person).id, title: "Card #{i}",
        position: i + 1, created_at: now, updated_at: now }
    end)
    ids = Card.where(column: column).where.not(position: 0).ids
    Step.insert_all(ids.map { |id| { card_id: id, title: "Step", position: 0, created_at: now, updated_at: now } })
    CardAssignment.insert_all(ids.map { |id| { card_id: id, member_id: members(:person).id, created_at: now, updated_at: now } })

    many = queries_for_board
    assert_select ".card-tile", 503
    assert_equal few, many, "the same number of queries with 3 cards as with 503"
  end

  test "board and table views expose label, on-hold and overdue filters and table opens card drawer" do
    get project_board_path(@project, @board)
    assert_response :success
    assert_select "select[data-board-filter-target='label']"
    assert_select "button[data-board-filter-target='onHold']"
    assert_select "button[data-board-filter-target='overdue']"
    assert_select ".card-tile[data-card-labels][data-card-on-hold][data-card-overdue]"
    assert_select "aside.card-drawer[role='dialog'][aria-modal='true'][tabindex='-1']"
    assert_select "kbd[data-keyboard-shortcuts-target='modKey']"

    get project_board_path(@project, @board, view: "table")
    assert_response :success
    assert_select "select[data-board-table-target='assignee']"
    assert_select "select[data-board-table-target='label']"
    assert_select "button[data-board-table-target='onHold']"
    assert_select "button[data-board-table-target='overdue']"
    assert_select "#board-table tbody tr a.item-title[data-turbo-frame='card_drawer'][data-action='click->card-drawer#open']"
  end

  test "the filter in the address is rendered into the controls" do
    label = Label.create_for(project: @project, by: members(:person), name: "Framing")
    get project_board_path(@project, @board, q: "frame", assignee: members(:teammate).id, label: label.id, hold: "1", overdue: "1")
    assert_select "input[data-board-filter-target='query'][value='frame']"
    assert_select "select[data-board-filter-target='assignee'] option[selected][value='#{members(:teammate).id}']"
    assert_select "select[data-board-filter-target='label'] option[selected][value='#{label.id}']"
    assert_select "button[data-board-filter-target='onHold'][aria-pressed='true']"
    assert_select "button[data-board-filter-target='overdue'][aria-pressed='true']"
    assert_select "button[data-board-filter-target='clear']:not([hidden])"

    get project_board_path(@project, @board, view: "table", overdue: "1")
    assert_select "button[data-board-table-target='overdue'][aria-pressed='true']"
    assert_select "button[data-board-table-target='onHold'][aria-pressed='false']"

    get project_board_path(@project, @board)
    assert_select "button[data-board-filter-target='clear'][hidden]"
    assert_select "button[data-board-filter-target='overdue'][aria-pressed='false']"
  end

  test "the assignee filter and bulk Assign list the team, not clients" do
    client = Member.create!(name: "Cleo Client", email_address: "cleo@example.com", password: "password123")
    Membership.create!(project: @project, member: client, role: "client")

    get project_board_path(@project, @board)
    assert_select "select[data-board-filter-target='assignee'] option", text: "Sam Teammate"
    assert_select "select[data-board-filter-target='assignee'] option", text: /Cleo/, count: 0
    assert_select "#cards-bulk-form select[name='assignee_id'] option", text: /Cleo/, count: 0

    get project_board_path(@project, @board, view: "table")
    assert_select "select[data-board-table-target='assignee'] option", text: /Cleo/, count: 0
  end

  test "archived cards show the true count, page past 50, and restore from the list" do
    column = columns(:alpha_done)
    now = Time.current
    Card.insert_all(60.times.map do |i|
      { board_id: @board.id, column_id: column.id, created_by_id: members(:person).id, title: "Old #{i}",
        archived_at: now - i.minutes, created_at: now, updated_at: now }
    end)

    get project_board_path(@project, @board)
    assert_select "#archived-cards summary", "Archived cards (61)"
    assert_select "#archived-cards li", 50
    assert_select "#archived-cards a[href*='archived_page=2']", "Older"

    get project_board_path(@project, @board, archived_page: 2)
    assert_select "#archived-cards[open] li", 11
    assert_select "#archived-cards li", text: /Old permit/
    assert_select "#archived-cards a[href*='archived_page=1']", "Newer"

    delete project_card_archive_path(@project, cards(:old_permit)), params: { return_to: "board" }
    assert_redirected_to project_board_path(@project, @board)
    assert_not cards(:old_permit).reload.archived?
    get project_board_path(@project, @board)
    assert_select "#archived-cards summary", "Archived cards (60)"
    assert_select "#archived-cards li form button[aria-label='Restore Old 0']", "Restore"
  end

  test "the column automation badge has a name" do
    columns(:alpha_doing).create_automation!(auto_enable_vote: true, configured_by: members(:person))
    get project_board_path(@project, @board)
    assert_select ".column-automation-badge[role='img'][aria-label='Column automation: Auto-open vote']"
  end

  test "table cells for nothing are blank, and rows carry their own words for the filter" do
    get project_board_path(@project, @board, view: "table")
    assert_select "#board-table td", text: "—", count: 0
    assert_select "#board-table tr[data-card-search='Frame the walls To do']"
  end

  private
    def queries_for_board
      count = 0
      counter = ->(*, payload) { count += 1 unless payload[:name].in?([ "SCHEMA", "TRANSACTION" ]) || payload[:cached] }
      ActiveSupport::Notifications.subscribed(counter, "sql.active_record") do
        get project_board_path(@project, @board)
      end
      assert_response :success
      count
    end
end
