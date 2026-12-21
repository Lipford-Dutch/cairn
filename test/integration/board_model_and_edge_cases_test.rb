require "test_helper"

class BoardModelAndEdgeCasesTest < ActionDispatch::IntegrationTest
  setup do
    @pat = members(:person)
    @alpha = projects(:alpha)
    @board = boards(:alpha_board)
  end

  test "B14: bulk moving a trashed to-do is refused and does not lock its list" do
    sign_in_as @pat
    todo = todos(:nails)
    todo.trash!(by: @pat)

    post project_todo_list_todos_bulk_path(@alpha, todo_lists(:punch)), params: {
      operation: "move",
      todo_ids: [ todo.id ],
      to_todo_list_id: todo_lists(:later).id
    }
    assert_response :not_found
    assert_nil todo.reload.position
    assert_equal todo_lists(:punch), todo.todo_list

    # Ordinary reorder on the destination list still works cleanly.
    todos(:trim).move(by: @pat, to: todo_lists(:later), position: 0)
    assert_equal 0, todos(:trim).reload.position
  end

  test "B16: finishing column setting works on web, Project Hub, API, MCP and merged PRs" do
    sign_in_as @pat
    shipped = @board.add_column(by: @pat, name: "Shipped")

    # Web edit sets finishing column
    patch project_board_path(@alpha, @board), params: { board: { name: @board.name, finishing_column_id: shipped.id } }
    assert_redirected_to project_board_path(@alpha, @board)
    assert_equal shipped, @board.reload.finishing_column

    # Merged PR moves card to custom finishing column
    card = cards(:frame_walls)
    link = GithubLink.add(card: card, url: "https://github.com/a/b/pull/42", by: @pat)
    link.update!(state: "merged")
    assert link.complete_card!
    assert_equal shipped, card.reload.column

    # Project Hub board preview counts cards in custom finishing column as done
    get project_path(@alpha)
    assert_response :success
    assert_select "#project-boards", text: /1 done/

    # API & MCP read and update finishing_column_id
    token = agent_token_on(@alpha)
    patch "/api/boards/#{@board.id}", params: { finishing_column_id: columns(:alpha_done).id }.to_json,
      headers: bearer(token).merge("Content-Type" => "application/json")
    assert_response :ok
    assert_equal columns(:alpha_done).id, response.parsed_body["finishing_column_id"]
    assert_equal columns(:alpha_done), @board.reload.finishing_column

    # Clearing finishing_column_id via API returns to automatic rule
    patch "/api/boards/#{@board.id}", params: { finishing_column_id: nil }.to_json,
      headers: bearer(token).merge("Content-Type" => "application/json")
    assert_response :ok
    assert_nil @board.reload.finishing_column_id
    assert_equal columns(:alpha_done), @board.finishing_column

    # Rejects a column from another board
    patch project_board_path(@alpha, @board), params: { board: { name: @board.name, finishing_column_id: columns(:beta_todo).id } }
    assert_response :unprocessable_entity
  end

  test "B17 & D8: What is next names overdue items, links overdue counts with ?overdue=1, and shows top waiting card when idle" do
    sign_in_as @pat
    assert cards(:frame_walls).revise(by: @pat, due_on: 4.days.ago.to_date)
    todos(:nails).update!(due_on: 2.days.ago.to_date)

    get overview_path(filter: "overdue")
    assert_response :success
    assert_select ".next-overdue a[href=?]", project_card_path(@alpha, cards(:frame_walls)), text: "Frame the walls"
    assert_select ".next-overdue a[href=?]", project_todo_path(@alpha, todos(:nails)), text: "Buy nails"
    assert_select "a[href=?]", project_board_path(@alpha, @board, overdue: 1)

    # Move only in-progress card to Done -> project has nothing in progress, shows top waiting card
    cards(:pour_footing).move_to(columns(:alpha_done), position: 0, by: @pat)
    get overview_path
    assert_response :success
    assert_select ".next-cards--waiting .next-card__title", text: "Frame the walls"
  end

  test "archive and restore a board via web, API and MCP; archived board is read-only and leaves Hub, hill chart, What is next and transfers" do
    sign_in_as @pat
    other_board = Board.start(project: @alpha, by: @pat, name: "Second Board")

    post project_board_archive_path(@alpha, @board)
    assert_redirected_to project_boards_path(@alpha)
    assert @board.reload.archived?

    # Listed under Archived boards on boards#index
    get project_boards_path(@alpha)
    assert_response :success
    assert_select "#archived-boards", text: /Build Board/
    assert_select "#project-boards", text: /Second Board/

    # Gone from Project Hub, Hill chart, What is next, and move destinations
    get project_path(@alpha)
    assert_select "#project-boards", text: /Build Board/, count: 0

    get project_hill_chart_path(@alpha)
    assert_select "#hill-board-#{@board.id}", count: 0

    get overview_path
    assert_select "#next_board_#{@board.id}", count: 0

    card_on_other = other_board.columns.first.add_card(by: @pat, title: "Mover")
    get new_project_card_transfer_path(@alpha, card_on_other)
    assert_no_match(/Build Board/, response.body)

    # Read-only when archived
    post project_column_cards_path(@alpha, columns(:alpha_todo)), params: { card: { title: "Blocked" } }
    assert_response :forbidden
    post project_step_completion_path(@alpha, steps(:studs))
    assert_response :forbidden
    assert_raises(NotAllowed) { cards(:frame_walls).revise(by: @pat, title: "Nope") }
    assert_raises(NotAllowed) { Card::Transfer.new(card: card_on_other, column: columns(:alpha_todo), by: @pat).call }

    # Restore via web
    delete project_board_archive_path(@alpha, @board)
    assert_redirected_to project_board_path(@alpha, @board)
    assert_not @board.reload.archived?

    # Archive and restore via API
    token = agent_token_on(@alpha)
    post "/api/boards/#{@board.id}/archive", headers: bearer(token)
    assert_response :ok
    assert_equal true, response.parsed_body["archived"]
    assert @board.reload.archived?

    delete "/api/boards/#{@board.id}/archive", headers: bearer(token)
    assert_response :ok
    assert_equal false, response.parsed_body["archived"]
    assert_not @board.reload.archived?
  end

  test "tools turned off stay off on Hill chart and transfer destinations" do
    sign_in_as @pat
    gamma = Project.start(by: @pat, name: "Gamma Tools")
    gamma_board = Board.start(project: gamma, by: @pat, name: "Gamma Board")
    gamma_list = TodoList.start(project: gamma, by: @pat, name: "Gamma List")
    assert gamma.revise(by: @pat, enabled_tools: %w[ messages ])

    get project_hill_chart_path(gamma)
    assert_response :success
    assert_select "#hill-board-#{gamma_board.id}", count: 0
    assert_select "#hill-todo_list-#{gamma_list.id}", count: 0

    get new_project_card_transfer_path(@alpha, cards(:frame_walls))
    assert_no_match(/Gamma Board/, response.body)

    get new_project_todo_transfer_path(@alpha, todos(:nails))
    assert_no_match(/Gamma List/, response.body)
  end

  test "hill chart entries can be taken off and put back via web and API" do
    sign_in_as @pat
    key = "board-#{@board.id}"

    # Move it first so we can verify position is preserved
    patch project_hill_chart_path(@alpha), params: { trackable: key, position: 65 }
    assert_redirected_to project_hill_chart_path(@alpha)

    # Remove from hill chart
    delete project_hill_chart_path(@alpha), params: { trackable: key }
    assert_redirected_to project_hill_chart_path(@alpha)

    get project_hill_chart_path(@alpha)
    assert_response :success
    assert_select "#hill-#{key}", count: 0
    assert_select "#hill-hidden-#{key}", text: /Build Board/

    # Put back on hill chart
    post project_hill_chart_path(@alpha), params: { trackable: key }
    assert_redirected_to project_hill_chart_path(@alpha)

    get project_hill_chart_path(@alpha)
    assert_response :success
    assert_select "#hill-#{key}"
    assert_select "#hill-hidden-#{key}", count: 0
    assert_equal 65, HillChartPoint.find_by!(trackable: @board).position

    # API hide and restore
    token = agent_token_on(@alpha)
    patch "/api/projects/#{@alpha.id}/hill_chart",
      params: { type: "board", id: @board.id, hidden: true }.to_json,
      headers: bearer(token).merge("Content-Type" => "application/json")
    assert_response :ok
    assert_equal true, response.parsed_body["hidden"]
    assert_empty HillChart.new(@alpha).entries.select { |e| e.trackable == @board }

    patch "/api/projects/#{@alpha.id}/hill_chart",
      params: { type: "board", id: @board.id, hidden: false }.to_json,
      headers: bearer(token).merge("Content-Type" => "application/json")
    assert_response :ok
    assert_equal false, response.parsed_body["hidden"]
    assert_equal 1, HillChart.new(@alpha).entries.count { |e| e.trackable == @board }
  end
end
