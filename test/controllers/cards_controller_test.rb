require "test_helper"

class CardsControllerTest < ActionDispatch::IntegrationTest
  include ActionView::RecordIdentifier

  setup do
    @project = projects(:alpha)
    @card = cards(:frame_walls)
    sign_in_as members(:person)
  end

  test "add a card to a column" do
    post project_column_cards_path(@project, columns(:alpha_doing)), params: { card: { title: "Set trusses" } }
    assert_redirected_to project_board_path(@project, boards(:alpha_board), anchor: dom_id(columns(:alpha_doing)))
    assert_equal "Set trusses", Card.active.where(column: columns(:alpha_doing)).ordered.last.title
  end

  test "the card page shows its details and steps" do
    get project_card_path(@project, @card)
    assert_response :success
    assert_select "h1", "Frame the walls"
    assert_select "#steps-progress", "1 of 3 done"
    assert_select ".step__title", /Lay out the plates/
  end

  test "edit a card" do
    get edit_project_card_path(@project, @card)
    assert_response :success
    patch project_card_path(@project, @card), params: { card: {
      title: "Frame it", description: "<p>2x6</p>", due_on: "2026-12-20", assignee_ids: [ "", members(:person).id ] } }
    assert_redirected_to project_card_path(@project, @card)
    @card.reload
    assert_equal [ "Frame it", Date.new(2026, 12, 20), [ members(:person) ] ], [ @card.title, @card.due_on, @card.assignees.to_a ]
  end

  test "an assignee off the project is refused" do
    patch project_card_path(@project, @card), params: { card: { assignee_ids: [ members(:other).id ] } }
    assert_response :unprocessable_entity
    assert_empty @card.reload.assignees
  end

  test "move a card with JSON, as the board does" do
    patch project_card_placement_path(@project, @card, format: :json),
      params: { placement: { column_id: columns(:alpha_doing).id, position: 0 } }, as: :json
    assert_response :no_content
    assert_equal [ columns(:alpha_doing), 0 ], [ @card.reload.column, @card.position ]
  end

  test "move a card with the form, using a 1-based place" do
    patch project_card_placement_path(@project, @card), params: { placement: { column_id: columns(:alpha_todo).id, place: 2 } }
    assert_redirected_to project_card_path(@project, @card)
    assert_equal 1, @card.reload.position
  end

  test "a card cannot be moved to a column on another board" do
    sign_in_as members(:owner)
    patch project_card_placement_path(@project, @card, format: :json),
      params: { placement: { column_id: columns(:beta_todo).id, position: 0 } }, as: :json
    assert_response :not_found
    assert_equal columns(:alpha_todo), @card.reload.column
  end

  test "archive and restore" do
    post project_card_archive_path(@project, @card)
    assert @card.reload.archived?
    delete project_card_archive_path(@project, @card)
    assert_not @card.reload.archived?
  end

  test "add, tick, reorder, edit and remove steps" do
    post project_card_steps_path(@project, @card), params: { step: { title: "Brace", assignee_id: members(:person).id, due_on: "2026-12-03" } }
    step = @card.steps.reload.last
    assert_equal [ "Brace", members(:person) ], [ step.title, step.assignee ]

    post project_step_completion_path(@project, step)
    assert step.reload.completed?
    delete project_step_completion_path(@project, step)
    assert_not step.reload.completed?

    patch project_step_position_path(@project, step), params: { position: 0 }
    assert_equal "Brace", @card.steps.reload.first.title

    patch project_step_path(@project, step), params: { step: { title: "Brace walls", assignee_id: "" } }
    assert_equal [ "Brace walls", nil ], [ step.reload.title, step.assignee ]

    delete project_step_path(@project, step)
    assert_not Step.exists?(step.id)
  end

  test "a step draft for another card cannot be added here" do
    assert_no_difference "Step.count" do
      post project_card_steps_path(@project, @card), params: { step: { title: "Brace", card_id: cards(:hang_doors).id } }
    end
    assert_response :unprocessable_content
  end

  # Records are found through the project in the URL, so an id from a project
  # you are not on is not found even under a project you are on.
  test "another project's records are not found through your project" do
    beta = { board: boards(:beta_board), column: columns(:beta_todo), card: cards(:beta_card), step: steps(:beta_step) }
    requests = [
      [ :get, project_board_path(@project, beta[:board]) ],
      [ :post, project_board_columns_path(@project, beta[:board]) ],
      [ :patch, project_column_path(@project, beta[:column]) ],
      [ :delete, project_column_path(@project, beta[:column]) ],
      [ :patch, project_column_position_path(@project, beta[:column]) ],
      [ :post, project_column_cards_path(@project, beta[:column]) ],
      [ :get, project_card_path(@project, beta[:card]) ],
      [ :patch, project_card_path(@project, beta[:card]) ],
      [ :patch, project_card_placement_path(@project, beta[:card]) ],
      [ :post, project_card_archive_path(@project, beta[:card]) ],
      [ :post, project_card_steps_path(@project, beta[:card]) ],
      [ :patch, project_step_path(@project, beta[:step]) ],
      [ :delete, project_step_path(@project, beta[:step]) ],
      [ :post, project_step_completion_path(@project, beta[:step]) ],
      [ :patch, project_step_position_path(@project, beta[:step]) ]
    ]
    requests.each do |verb, path|
      process verb, path, params: { position: 0, column: { name: "x" }, card: { title: "x" }, step: { title: "x" },
        placement: { column_id: beta[:column].id } }
      assert_response :not_found, "#{verb} #{path}"
    end
    assert_equal "Secret card", cards(:beta_card).reload.title
    assert_not steps(:beta_step).reload.completed?
  end

  test "card rail renders inline assignee picker and updates assignees inside card drawer" do
    sign_in_as members(:person)
    card = cards(:frame_walls)

    get project_card_path(@project, card), headers: { "Turbo-Frame" => "card_drawer" }
    assert_response :success
    assert_select "turbo-frame#card_drawer #card-assignees details.assignee-picker"
    assert_select "#card-assignees input[type='checkbox'][name='card[assignee_ids][]'][value='#{members(:teammate).id}']"

    patch project_card_path(@project, card),
      params: { card: { assignee_ids: [ "", members(:teammate).id ] } },
      headers: { "Turbo-Frame" => "card_drawer" }
    assert_redirected_to project_card_path(@project, card)
    assert_equal [ members(:teammate).id ], card.reload.assignee_ids
  end
end
