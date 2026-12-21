require "test_helper"

class CardAndKanbanPolishTest < ActionDispatch::IntegrationTest
  setup do
    @alpha = projects(:alpha)
    @board = boards(:alpha_board)
    @card = cards(:frame_walls)
    @pat = members(:person)
  end

  test "empty vote panel is tucked into the action menu and reaction trigger renders as a styled pill" do
    sign_in_as @pat
    get project_card_path(@alpha, @card)
    assert_response :success

    assert_no_match(/Need a partnership decision/, response.body)
    assert_select "section.vote-panel", count: 0
    assert_select "##{ActionView::RecordIdentifier.dom_id(@card, :vote_panel)}[hidden]"
    assert_select ".menu__vote summary", text: /Decision vote/
    assert_select ".reactions-picker__trigger[aria-label='Add reaction']"
    assert_select ".reactions-picker__label", count: 0
  end

  test "archived card steps and labels are read-only" do
    @card.add_step(by: @pat, title: "Measure twice")
    label = Label.create!(project: @alpha, name: "Blocked", color: "coral")
    @card.labels << label
    @card.archive!(by: @pat)

    sign_in_as @pat
    get project_card_path(@alpha, @card)
    assert_response :success

    assert_select "#steps .step__title", text: /Measure twice/
    assert_select "#steps .step__handle", count: 0
    assert_select "#steps button.todo__check", count: 0
    assert_select "#steps .step__edit", count: 0
    assert_select "#steps form.step-add", count: 0
    assert_select ".card-label", text: /Blocked/
    assert_select ".detail-layout__rail .label-picker:not(.assignee-picker)", count: 0
  end

  test "linked GitHub PR badge renders on Kanban card tile and in the card drawer header" do
    link = GithubLink.add(card: @card, url: "https://github.com/Lipford-Dutch/cairn/pull/57", by: @pat)
    link.update!(state: "merged", ci_status: "passing", title: "Release v0.4.0")

    sign_in_as @pat
    get project_board_path(@alpha, @board)
    assert_response :success
    assert_select "##{ActionView::RecordIdentifier.dom_id(@card)} .gh-chip--compact.gh-chip--merged", text: /#57 · Merged · CI passing/

    get project_card_path(@alpha, @card), headers: { "Turbo-Frame" => "card_drawer" }
    assert_response :success
    assert_select ".card-drawer__bar .card-drawer__github a.gh-chip--merged[href=?]", link.url, text: /#57 · Merged · CI passing/
  end

  test "Kanban columns get semantic accent tones and Done column shows date-group dividers across days" do
    done_col = columns(:alpha_done)
    review_col = @board.columns.create!(name: "Figuring it out", position: 10)
    vote_col = @board.columns.create!(name: "Needs a vote", position: 11)

    today_card = done_col.add_card(by: @pat, title: "Finished today")
    yesterday_card = done_col.add_card(by: @pat, title: "Finished yesterday")
    earlier_card = done_col.add_card(by: @pat, title: "Finished last week")

    today_card.update_column(:updated_at, Time.current)
    yesterday_card.update_column(:updated_at, 1.day.ago)
    earlier_card.update_column(:updated_at, 5.days.ago)

    sign_in_as @pat
    get project_board_path(@alpha, @board)
    assert_response :success

    assert_select "##{ActionView::RecordIdentifier.dom_id(columns(:alpha_todo))}.board-column--tone-default"
    assert_select "##{ActionView::RecordIdentifier.dom_id(columns(:alpha_doing))}.board-column--tone-doing"
    assert_select "##{ActionView::RecordIdentifier.dom_id(done_col)}.board-column--tone-done"
    assert_select "##{ActionView::RecordIdentifier.dom_id(review_col)}.board-column--tone-review"
    assert_select "##{ActionView::RecordIdentifier.dom_id(vote_col)}.board-column--tone-vote"

    assert_select "##{ActionView::RecordIdentifier.dom_id(done_col)} .card-list__date-pill", text: "Today"
    assert_select "##{ActionView::RecordIdentifier.dom_id(done_col)} .card-list__date-pill", text: "Yesterday"
    assert_select "##{ActionView::RecordIdentifier.dom_id(done_col)} .card-list__date-pill", text: "Earlier"
  end

  test "Done column omits date-group dividers when all cards were updated on the same day" do
    done_col = columns(:alpha_done)
    done_col.active_cards.update_all(updated_at: Time.current)
    done_col.add_card(by: @pat, title: "Also today")

    sign_in_as @pat
    get project_board_path(@alpha, @board)
    assert_response :success

    assert_select "##{ActionView::RecordIdentifier.dom_id(done_col)} .card-list__date-divider", count: 0
  end
end
