require "application_system_test_case"

# What the consistency pass changed on screen, checked in the browser
# (2026-12-21 review: D4, D6, D18, B27, B39, B43, B44, B45, and the board's
# bulk bar and drawer).
class ShellConsistencyTest < ApplicationSystemTestCase
  setup do
    @pat = members(:person)
    @project = projects(:alpha)
    @board = boards(:alpha_board)
  end

  test "D4: on a tool page, an item page and Labels the content starts at the header's left edge" do
    @project.labels.create!(name: "Blocked", color: Label::COLORS.first)
    sign_in @pat
    {
      project_todo_lists_path(@project) => "#todo-lists",
      project_messages_path(@project) => "#messages, #pinned-messages",
      project_labels_path(@project) => "#project-labels",
      project_card_path(@project, cards(:frame_walls)) => ".detail-layout"
    }.each do |path, content|
      visit path
      crumb = find("nav.breadcrumb").rect.x
      title = find(".page-heading h1").rect.x
      body = find(content, match: :first).rect.x
      assert_in_delta crumb, title, 1, "#{path}: the h1 sits under the breadcrumb"
      assert_in_delta crumb, body, 1, "#{path}: the content starts at the header's edge"
      assert_selector ".page-heading__actions #project-tools-menu"
    end
  end

  test "D13: on the home list the text takes the row and the avatars end it" do
    page.current_window.resize_to(1440, 900)
    @project.update!(description: "Single-player bank-shot challenges on a frontier saloon circuit. Track games, wagers and rivals across every town on the line.")
    sign_in @pat
    row = find("#project_#{@project.id}")
    description = row.find(".project-item__desc").rect
    avatars = row.find(".project-avatars").rect
    assert_operator description.width, :>=, 30 * 16, "the description has room"
    assert_operator (row.rect.x + row.rect.width) - (avatars.x + avatars.width), :<=, 2 * 16, "the avatars end the row"

    page.current_window.resize_to(390, 844)
    row = find("#project_#{@project.id}")
    assert_operator row.find(".project-avatars").rect.y, :>, row.find(".project-item__desc").rect.y, "on a phone the avatars go under the text"
  end

  test "People rows keep each person's avatar beside their name" do
    sign_in @pat
    [ [ 1440, 900 ], [ 390, 844 ] ].each do |size|
      page.current_window.resize_to(*size)
      visit project_people_path(@project)
      row = find("#project-members .member-row", text: "Pat Person")
      avatar = row.find(".avatar").rect
      name = row.find(".member-row__name").rect
      assert_operator avatar.x + avatar.width, :<=, name.x + 1, "the avatar sits left of the name at #{size.first}px"
      assert_operator name.y, :<, avatar.y + avatar.height, "and on the same line at #{size.first}px"
    end
  end

  test "B39: a label chip keeps its dot beside its name" do
    @project.labels.create!(name: "Blocked", color: Label::COLORS.first)
    sign_in @pat
    visit project_labels_path(@project)
    chip = find("#project-labels .card-label", text: "Blocked")
    dot = chip.find(".card-label__dot").rect
    name = chip.find("span", text: "Blocked", exact_text: true).rect
    assert_operator dot.x + dot.width, :<=, name.x + 1, "the dot sits left of the name"
    assert_in_delta dot.y + dot.height / 2, name.y + name.height / 2, 4, "on the same line"
  end

  test "D6: each Project Hub card is as tall as what is in it" do
    sign_in @pat
    visit project_path(@project)
    gaps = evaluate_script(<<~JS)
      Array.from(document.querySelectorAll(".project-hub__gallery .hub-card")).map((card) => {
        const body = card.querySelector(".hub-card__body")
        return body.getBoundingClientRect().bottom - body.lastElementChild.getBoundingClientRect().bottom
      })
    JS
    assert_operator gaps.size, :>=, 3
    gaps.each { |gap| assert_operator gap, :<, 2, "a card holds empty space below its contents" }
  end

  test "B27, B43: Ctrl+K makes a link in the editor and opens the palette elsewhere; the hints name this computer's key" do
    mac = page.evaluate_script("/Mac/.test(navigator.platform)")
    sign_in @pat
    visit new_project_message_path(@project)
    editor = find("lexxy-editor [contenteditable=true]", match: :first)
    editor.click
    editor.send_keys([ :control, "k" ])
    assert_selector "lexxy-editor button[name=link][aria-expanded=true]"
    assert_no_selector "dialog.command-palette[open]"

    visit projects_path
    find("body").send_keys([ :control, "k" ])
    assert_selector "dialog.command-palette[open]"
    within("dialog.command-palette") do
      assert_selector ".command-palette__help kbd", text: mac ? "⌘" : "Ctrl", visible: :all
      assert_no_selector ".command-palette__help kbd", text: mac ? "Ctrl" : "⌘", visible: :all
    end
    find("#command-palette-q").send_keys(:escape)
    assert_no_selector "dialog.command-palette[open]"

    find("body").send_keys("?")
    within("#keyboard-shortcuts-dialog") do
      row = find(".shortcuts-list__row", text: "Command palette")
      assert_selector "kbd", text: mac ? "⌘K" : "Ctrl K"
      assert row.has_selector?("kbd", text: "/")
    end
  end

  test "the bulk bar keeps Move, Assign and Set due date in one row and folds the rest into More" do
    page.current_window.resize_to(1440, 900)
    sign_in @pat
    visit project_board_path(@project, @board)
    click_on "Select"
    check "Select Frame the walls"
    check "Select Hang the doors"
    bar = find("#cards-bulk-form")
    within(bar) do
      %w[ Move Assign ].each { |word| assert_button word, exact: true }
      assert_button "Set due date"
      assert_no_button "Archive"
      assert_no_button "Move to trash"
    end
    assert_operator bar.rect.width, :<=, 1440
    assert_operator bar.rect.height, :<, 64, "the bar fits on one row"

    find("#bulk-bar-more > summary").click
    within("#bulk-bar-more") do
      assert_button "Archive"
      assert_button "Move to trash"
      assert_button "Clear due date"
    end

    page.current_window.resize_to(390, 844)
    find("#bulk-bar-more > summary").click unless has_selector?("#bulk-bar-more[open]", wait: 0)
    items = find("#bulk-bar-more .bulk-bar__more-items").rect
    assert_operator items.x, :>=, 0
    assert_operator items.x + items.width, :<=, 390, "the More menu stays on screen on a phone"
    accept_question("Move the selected cards to trash? They can be restored for 30 days.") { within("#bulk-bar-more") { click_on "Move to trash" } }
    assert_text "2 cards updated."
    assert_no_selector ".card-tile", text: "Frame the walls"
  end

  test "an edit in the quick-peek drawer leaves no notice for the board behind" do
    sign_in @pat
    visit project_board_path(@project, @board)
    click_on "Frame the walls"
    within("#card-drawer") do
      select "High", from: "Priority"
      assert_selector ".priority-meta", text: "High"
      select "Done", from: "Column"
      assert_select "Column", selected: "Done"
    end
    find("#card-drawer").send_keys(:escape)
    visit project_board_path(@project, @board)
    assert_selector "h1", text: @board.name
    assert_no_text "Card saved."
    assert_no_text "Card moved."
  end

  test "Edit on a comment in the quick-peek drawer opens its page" do
    comment = cards(:frame_walls).comment(by: @pat, body: "Mind the header")
    sign_in @pat
    visit project_board_path(@project, @board)
    click_on "Frame the walls"
    within("#card-drawer") do
      find(".comment__menu > summary").click
      find(".comment__menu a", text: "Edit").click
    end
    assert_current_path edit_project_comment_path(@project, comment)
    assert_no_text "Content missing"
  end

  test "D18: the hill chart's words stay readable on a phone" do
    page.current_window.resize_to(390, 844)
    sign_in @pat
    visit project_hill_chart_path(@project)
    sizes = evaluate_script(<<~JS)
      (() => {
        const svg = document.querySelector(".hill-chart__svg")
        const scale = svg.getBoundingClientRect().width / svg.viewBox.baseVal.width
        return Array.from(svg.querySelectorAll(".hill-chart__label, .hill-chart__phase"))
          .map((text) => parseFloat(getComputedStyle(text).fontSize) * scale)
      })()
    JS
    assert sizes.any?
    sizes.each { |size| assert_operator size, :>=, 13, "hill chart text is #{size.round(1)}px on screen" }
  end

  test "B44, B45: a wrong password keeps the email; not allowed is a page with a way back" do
    visit new_session_path
    fill_in "Email address", with: @pat.email_address
    fill_in "Password", with: "not the password"
    click_on "Sign in"
    assert_text "do not match"
    assert_field "Email address", with: @pat.email_address

    fill_in "Password", with: "password123"
    click_on "Sign in"
    assert_selector "summary[aria-label='Account']"
    visit new_session_path
    assert_no_field "Password"

    visit admin_path
    assert_selector "#not-allowed h1", text: "Not allowed"
    assert_selector "nav.dock__nav"
    within("#not-allowed") { click_on "Back to your projects" }
    assert_selector "h1", text: "Projects"
  end
end
