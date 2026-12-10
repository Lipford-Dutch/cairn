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
