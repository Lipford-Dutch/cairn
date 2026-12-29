require "test_helper"

class TrashControllerTest < ActionDispatch::IntegrationTest
  test "the trash calls a project document a doc" do
    sign_in_as members(:person)
    doc = notes(:spec)
    doc.trash!(by: members(:person))
    get project_trash_path(doc.project)
    assert_select "#trash_note_#{doc.id} .trash-row__meta span", text: "Doc"
  end

  test "member can trash, view, restore and permanently delete an item" do
    sign_in_as members(:person)
    alpha = projects(:alpha)
    card = cards(:frame_walls)

    post project_trash_item_path(alpha, "card", card)
    assert_redirected_to project_board_path(alpha, card.board)
    assert card.reload.trashed?

    get project_card_path(alpha, card)
    assert_response :not_found

    get project_trash_path(alpha)
    assert_response :success
    assert_match card.title, response.body

    patch project_restore_trash_item_path(alpha, "card", card)
    assert_redirected_to project_trash_path(alpha)
    assert_not card.reload.trashed?

    post project_trash_item_path(alpha, "card", card)
    assert card.reload.trashed?

    assert_difference -> { Card.count }, -1 do
      delete project_purge_trash_item_path(alpha, "card", card)
    end
    assert_redirected_to project_trash_path(alpha)
  end

  test "cross-project trash access returns 404" do
    sign_in_as members(:person)
    alpha = projects(:alpha)
    beta = projects(:beta)
    beta_card = cards(:beta_card)

    post project_trash_item_path(alpha, "card", beta_card)
    assert_response :not_found
    assert_not beta_card.reload.trashed?

    beta_card.trash!(by: members(:other))

    get project_trash_path(beta)
    assert_response :not_found

    patch project_restore_trash_item_path(alpha, "card", beta_card)
    assert_response :not_found
    assert beta_card.reload.trashed?

    delete project_purge_trash_item_path(alpha, "card", beta_card)
    assert_response :not_found
    assert Card.exists?(beta_card.id)
  end

  test "another member's trashed draft is hidden from the Trash Bin" do
    alpha = projects(:alpha)
    draft = messages(:pats_draft)
    draft.trash!(by: members(:person))

    sign_in_as members(:teammate)
    get project_trash_path(alpha)
    assert_response :success
    assert_no_match(/Pat draft message/, response.body)

    patch project_restore_trash_item_path(alpha, "message", draft)
    assert_response :not_found
  end

  test "archived project forbids trashing items" do
    sign_in_as members(:person)
    archived = projects(:archived)
    card = cards(:archived_card)

    post project_trash_item_path(archived, "card", card)
    assert_response :forbidden
    assert_not card.reload.trashed?
  end

  test "trash rows show where cards and to-dos came from and hide actions when their list or board is archived" do
    sign_in_as members(:person)
    alpha = projects(:alpha)
    card = cards(:frame_walls)
    todo = todos(:nails)

    card.trash!(by: members(:person))
    todo.trash!(by: members(:person))

    get project_trash_path(alpha)
    assert_response :success
    assert_select "#trash_card_#{card.id} .trash-row__meta", text: /on Build Board · To do/
    assert_select "#trash_todo_#{todo.id} .trash-row__meta", text: /on Punch list/
    assert_select "#trash_todo_#{todo.id} button", text: "Restore"

    todo_lists(:punch).archive!(by: members(:person))
    boards(:alpha_board).archive!(by: members(:person))

    get project_trash_path(alpha)
    assert_response :success
    assert_select "#trash_todo_#{todo.id} .trash-row__archived", text: "Its list is archived"
    assert_select "#trash_todo_#{todo.id} button", count: 0
    assert_select "#trash_card_#{card.id} .trash-row__archived", text: "Its board is archived"
    assert_select "#trash_card_#{card.id} button", count: 0

    patch project_restore_trash_item_path(alpha, "todo", todo)
    assert_response :forbidden
    delete project_purge_trash_item_path(alpha, "todo", todo)
    assert_response :forbidden
    patch project_restore_trash_item_path(alpha, "card", card)
    assert_response :forbidden
  end
end
