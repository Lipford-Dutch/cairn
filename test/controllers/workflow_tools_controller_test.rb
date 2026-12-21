require "test_helper"

# The v0.3 workflow tools through the web: to-do groups, repeat and hold on
# the rails, moving and duplicating, and Select mode's bulk changes.
class WorkflowToolsControllerTest < ActionDispatch::IntegrationTest
  include ActionView::RecordIdentifier

  setup do
    @pat = members(:person)
    @alpha = projects(:alpha)
    @punch = todo_lists(:punch)
    sign_in_as @pat
  end

  test "add, rename and delete a group on a list" do
    post project_todo_list_todo_groups_path(@alpha, @punch), params: { todo_group: { name: "Kitchen" } }
    assert_redirected_to project_todo_list_path(@alpha, @punch)
    group = @punch.todo_groups.sole

    post project_todo_list_todos_path(@alpha, @punch), params: { todo: { title: "Tile", todo_group_id: group.id } }
    tile = Todo.find_by!(title: "Tile")
    assert_equal group, tile.todo_group

    get project_todo_list_path(@alpha, @punch)
    assert_select "##{dom_id(@punch, :todos)} ##{dom_id(todos(:nails))}"
    assert_select "##{dom_id(group)} h3", "Kitchen"
    assert_select "##{dom_id(group, :todos)} ##{dom_id(tile)}"
    assert_select "##{dom_id(group, :new_todo)} input[name='todo[todo_group_id]'][value='#{group.id}']"

    patch project_todo_list_todo_group_path(@alpha, @punch, group), params: { todo_group: { name: "Kitchen and bath" } }
    assert_equal "Kitchen and bath", group.reload.name

    delete project_todo_list_todo_group_path(@alpha, @punch, group)
    assert_redirected_to project_todo_list_path(@alpha, @punch)
    assert_nil tile.reload.todo_group_id
    assert_not TodoGroup.exists?(group.id)
  end

  test "dragging a to-do into a group" do
    group = TodoGroup.start(todo_list: @punch, by: @pat, name: "Kitchen")
    patch project_todo_position_path(@alpha, todos(:trim)), params: { position: 0, todo_list_id: @punch.id, todo_group_id: group.id }, as: :json
    assert_response :no_content
    assert_equal group, todos(:trim).reload.todo_group

    patch project_todo_position_path(@alpha, todos(:trim)), params: { position: 0, todo_list_id: @punch.id, todo_group_id: "" }, as: :json
    assert_nil todos(:trim).reload.todo_group_id
  end

  test "a group of another list is not found" do
    group = TodoGroup.start(todo_list: todo_lists(:later), by: @pat, name: "Later group")
    delete project_todo_list_todo_group_path(@alpha, @punch, group)
    assert_response :not_found
    assert TodoGroup.exists?(group.id)
  end

  test "set a card's repeat and hold from the rail, and see them on the board" do
    card = cards(:frame_walls)
    patch project_card_path(@alpha, card), params: { card: { recurrence_rule: "weekly" } }
    patch project_card_path(@alpha, card), params: { card: { on_hold: "1", on_hold_reason: "Waiting on lumber" } }
    card.reload
    assert_equal "weekly", card.recurrence_rule
    assert card.on_hold?

    get project_card_path(@alpha, card)
    assert_select "#card-recurrence select option[selected][value='weekly']"
    assert_select "#card-on-hold input[name='card[on_hold_reason]'][value='Waiting on lumber']"

    get project_board_path(@alpha, boards(:alpha_board))
    assert_select "##{dom_id(card)}.card-tile--on-hold .hold-note", /On hold/
    assert_select "##{dom_id(card)} .repeat-note[title='Repeats weekly']"
  end

  test "set a to-do's repeat and hold, shown on its row and on what is next" do
    todo = todos(:nails)
    patch project_todo_path(@alpha, todo), params: { todo: { recurrence_rule: "monthly", on_hold: "1", on_hold_reason: "Store closed" } }
    assert_redirected_to project_todo_path(@alpha, todo)

    get project_todo_list_path(@alpha, @punch)
    assert_select "##{dom_id(todo)}.todo--on-hold .hold-note"
    assert_select "##{dom_id(todo)} .repeat-note", /Repeats monthly/

    get overview_path
    assert_select "#next_#{dom_id(@alpha)} .hold-note", /1 on hold/
  end

  test "completing a repeating to-do on the list page starts the next one" do
    todos(:paint).revise(by: @pat, recurrence_rule: "weekly")
    assert_difference -> { @punch.todos.open.count }, 0 do
      post project_todo_completion_path(@alpha, todos(:paint))
    end
    assert_equal "Paint the door", @punch.todos.open.order(:id).last.title
  end

  test "move a card to another project's board" do
    gamma = Project.start(by: @pat, name: "Gamma")
    board = Board.start(project: gamma, by: @pat, name: "Gamma Board")
    card = cards(:frame_walls)

    get new_project_card_transfer_path(@alpha, card)
    assert_response :success
    assert_select "optgroup[label='Gamma · Gamma Board']"
    assert_select "optgroup[label*='Beta Secret']", count: 0
    assert_select "optgroup[label*='Old Job']", count: 0

    post project_card_transfer_path(@alpha, card), params: { transfer: { mode: "move", column_id: board.columns.first.id } }
    assert_redirected_to project_card_path(gamma, card)
    assert_equal board, card.reload.board
  end

  test "duplicate a card to the same board" do
    card = cards(:frame_walls)
    assert_difference -> { Card.count }, 1 do
      post project_card_transfer_path(@alpha, card), params: { transfer: { mode: "duplicate", column_id: columns(:alpha_doing).id } }
    end
    assert_equal columns(:alpha_todo), card.reload.column
  end

  test "move and duplicate a to-do" do
    get new_project_todo_transfer_path(@alpha, todos(:nails))
    assert_response :success
    post project_todo_transfer_path(@alpha, todos(:nails)), params: { transfer: { mode: "move", todo_list_id: todo_lists(:later).id } }
    assert_equal todo_lists(:later), todos(:nails).reload.todo_list
    assert_difference -> { Todo.count }, 1 do
      post project_todo_transfer_path(@alpha, todos(:trim)), params: { transfer: { mode: "duplicate", todo_list_id: todo_lists(:later).id } }
    end
  end

  test "bulk change cards on a board" do
    board = boards(:alpha_board)
    ids = [ cards(:frame_walls).id, cards(:hang_doors).id ]
    post project_board_cards_bulk_path(@alpha, board), params: { card_ids: ids, operation: "move", column_id: columns(:alpha_doing).id }
    assert_redirected_to project_board_path(@alpha, board)
    assert_equal "2 cards updated.", flash[:notice]
    assert Card.where(id: ids).all? { |card| card.column == columns(:alpha_doing) }

    post project_board_cards_bulk_path(@alpha, board), params: { card_ids: ids, operation: "archive" }
    assert Card.where(id: ids).all?(&:archived?)
  end

  test "bulk set due date needs a date; clear due date, priority, label, unassign and trash" do
    board = boards(:alpha_board)
    ids = [ cards(:frame_walls).id, cards(:hang_doors).id ]
    post project_board_cards_bulk_path(@alpha, board), params: { card_ids: ids, operation: "due", due_on: "2027-03-01" }
    post project_board_cards_bulk_path(@alpha, board), params: { card_ids: ids, operation: "due", due_on: "" }
    assert_equal "Choose a due date.", flash[:alert]
    assert Card.where(id: ids).all? { |card| card.due_on == Date.new(2027, 3, 1) }

    post project_board_cards_bulk_path(@alpha, board), params: { card_ids: ids, operation: "undue" }
    assert Card.where(id: ids).all? { |card| card.due_on.nil? }

    post project_board_cards_bulk_path(@alpha, board), params: { card_ids: ids, operation: "priority", priority: "urgent" }
    assert Card.where(id: ids).all? { |card| card.priority == "urgent" }

    label = Label.create_for(project: @alpha, by: @pat, name: "Framing")
    post project_board_cards_bulk_path(@alpha, board), params: { card_ids: ids, operation: "label", label_id: label.id }
    assert Card.where(id: ids).all? { |card| card.labels.include?(label) }

    post project_board_cards_bulk_path(@alpha, board), params: { card_ids: ids, operation: "assign", assignee_id: members(:teammate).id }
    post project_board_cards_bulk_path(@alpha, board), params: { card_ids: ids, operation: "unassign", assignee_id: members(:teammate).id }
    assert Card.where(id: ids).all? { |card| card.assignees.empty? }

    post project_board_cards_bulk_path(@alpha, board), params: { card_ids: ids, operation: "trash" }
    assert_equal "2 cards updated.", flash[:notice]
    assert Card.where(id: ids).all?(&:trashed?)
  end

  test "a bulk change with a card already in trash changes nothing" do
    cards(:hang_doors).trash!(by: @pat)
    post project_board_cards_bulk_path(@alpha, boards(:alpha_board)), params: { card_ids: [ cards(:frame_walls).id, cards(:hang_doors).id ], operation: "move", column_id: columns(:alpha_doing).id }
    assert_response :not_found
    assert_equal columns(:alpha_todo), cards(:frame_walls).reload.column
    assert_nil cards(:hang_doors).reload.position
  end

  test "bulk change to-dos on a list" do
    ids = [ todos(:nails).id, todos(:trim).id ]
    post project_todo_list_todos_bulk_path(@alpha, @punch), params: { todo_ids: ids, operation: "due", due_on: "2027-03-01" }
    assert Todo.where(id: ids).all? { |todo| todo.due_on == Date.new(2027, 3, 1) }

    post project_todo_list_todos_bulk_path(@alpha, @punch), params: { todo_ids: ids, operation: "due", due_on: "" }
    assert_match(/choose a due date/i, flash[:alert])
    assert Todo.where(id: ids).all? { |todo| todo.due_on == Date.new(2027, 3, 1) }

    post project_todo_list_todos_bulk_path(@alpha, @punch), params: { todo_ids: ids, operation: "clear_due" }
    assert Todo.where(id: ids).all? { |todo| todo.due_on.nil? }

    post project_todo_list_todos_bulk_path(@alpha, @punch), params: { todo_ids: ids, operation: "complete" }
    assert Todo.where(id: ids).all?(&:completed?)
  end

  test "a bulk change with a card from another board changes nothing" do
    other = Board.start(project: @alpha, by: @pat, name: "Other")
    stray = other.columns.first.add_card(by: @pat, title: "Stray")
    post project_board_cards_bulk_path(@alpha, boards(:alpha_board)), params: { card_ids: [ cards(:frame_walls).id, stray.id ], operation: "archive" }
    assert_response :not_found
    assert_not cards(:frame_walls).reload.archived?
  end

  test "a bulk change with no operation says so" do
    post project_board_cards_bulk_path(@alpha, boards(:alpha_board)), params: { card_ids: [ cards(:frame_walls).id ], operation: "explode" }
    assert_redirected_to project_board_path(@alpha, boards(:alpha_board))
    assert_match(/choose/i, flash[:alert])
  end

  test "board and list pages offer Select mode and its bar" do
    get project_board_path(@alpha, boards(:alpha_board))
    assert_select "#bulk-select-toggle", "Select"
    assert_select "form#cards-bulk-form[hidden] button[value='archive']"
    assert_select "input.bulk-select__box[form='cards-bulk-form'][name='card_ids[]']"

    get project_todo_list_path(@alpha, @punch)
    assert_select "form#todos-bulk-form[hidden] button[value='complete']"
    assert_select "input.bulk-select__box[form='todos-bulk-form'][name='todo_ids[]']", 3
  end

  test "an archived project's board has no Select mode" do
    get project_board_path(projects(:archived), boards(:archived_board))
    assert_select "#bulk-select-toggle", count: 0
    assert_select "#cards-bulk-form", count: 0
  end
end
