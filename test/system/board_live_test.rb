require "application_system_test_case"

# Two people on one board: what one does appears for the other without a reload.
class BoardLiveTest < ApplicationSystemTestCase
  include ActionView::RecordIdentifier

  setup do
    @project = projects(:alpha)
    @board = boards(:alpha_board)
  end

  def titles_in(name)
    find(".board-column", text: name) { |section| section.find("h2").text == name }.all(".card-tile__title").map(&:text)
  end

  test "a move, a new card and an edit in one session appear in the other" do
    sign_in members(:person)
    visit project_board_path(@project, @board)
    assert_selector ".card-tile", text: "Frame the walls"

    using_session(:owner) do
      sign_in members(:owner)
      visit project_board_path(@project, @board)
      find_button("Move Frame the walls").send_keys(:arrow_right)
      assert_selector "[aria-live]", text: "Moved Frame the walls to Doing", visible: :all
    end

    assert_selector ".board-column:nth-of-type(2) .card-tile", text: "Frame the walls", wait: 10
    assert_equal [ "Hang the doors" ], titles_in("To do")
    assert_equal [ "Frame the walls", "Pour the footing" ], titles_in("Doing")

    using_session(:owner) do
      within(find(".board-column", text: "Done") { |s| s.find("h2").text == "Done" }) do
        find("summary", text: "+ Add card").click
        fill_in "New card in Done", with: "Order the windows"
        click_on "Add card"
      end
      assert_selector ".card-tile", text: "Order the windows"
      cards(:hang_doors).revise(by: members(:owner), title: "Hang the front door")
    end

    assert_selector ".card-tile", text: "Order the windows", wait: 10
    assert_selector ".card-tile", text: "Hang the front door", wait: 10
  end

  test "open details menus and inline add inputs stay open across live morph refreshes" do
    sign_in members(:person)
    visit project_board_path(@project, @board)
    assert_selector ".card-tile", text: "Frame the walls"

    within(find(".board-column", text: "To do") { |s| s.find("h2").text == "To do" }) do
      find("summary", text: "+ Add card").click
      fill_in "New card in To do", with: "Draft card in progress"
    end
    find("#account-menu summary").click
    assert_selector "#account-menu[open]"

    using_session(:owner) do
      sign_in members(:owner)
      visit project_board_path(@project, @board)
      cards(:hang_doors).revise(by: members(:owner), title: "Hang the porch door")
    end

    assert_selector ".card-tile", text: "Hang the porch door", wait: 10
    assert_selector "#account-menu[open]"
    within(find(".board-column", text: "To do") { |s| s.find("h2").text == "To do" }) do
      assert_selector "details.column-add[open]"
      assert_equal "Draft card in progress", find_field("New card in To do").value
    end
  end

  test "a change by someone else keeps an open drawer, its typed comment, collapsed columns and the filter" do
    cards(:hang_doors).revise(by: members(:person), on_hold: true)
    cards(:frame_walls).revise(by: members(:person), on_hold: true)
    sign_in members(:person)
    visit project_board_path(@project, @board)
    assert_selector ".card-tile", text: "Frame the walls"

    click_on "Collapse Done"
    assert_selector ".board-column--collapsed", count: 1
    click_on "On hold"
    assert_no_selector ".card-tile", text: "Pour the footing"
    click_on "Frame the walls"
    editor = find("#card-drawer lexxy-editor")
    type_in editor, "Half a thought"
    assert_includes editor_value(editor), "Half a thought"

    using_session(:owner) do
      sign_in members(:owner)
      visit project_board_path(@project, @board)
      find_button("Move Pour the footing").send_keys(:arrow_right)
      assert_selector "[aria-live]", text: "Moved Pour the footing to Done", visible: :all
    end

    # The card arrives in the collapsed Done column, and the filter still hides it.
    assert_selector "##{dom_id(columns(:alpha_done))} .card-tile", text: "Pour the footing", visible: :all, wait: 10
    assert_no_selector ".card-tile", text: "Pour the footing"
    assert_equal [ "Frame the walls", "Hang the doors" ], all(".card-tile__title").map(&:text)
    assert_selector "button[aria-pressed='true']", text: "On hold"
    assert_equal "1", Rack::Utils.parse_query(URI(page.current_url).query)["hold"]

    assert_selector "#card-drawer h1", text: "Frame the walls"
    assert_includes editor_value(find("#card-drawer lexxy-editor")), "Half a thought"
    assert_selector ".board-column--collapsed", count: 1
    assert_selector ".board-column--collapsed h2", text: "Done", visible: :all
  end

  test "an open drawer follows what someone else does to the card and keeps what is being typed" do
    card = cards(:frame_walls)
    card.comment(by: members(:owner), body: "<p>An early word</p>")
    card.comments.sole.update_columns(created_at: 3.days.ago)
    sign_in members(:person)
    visit project_board_path(@project, @board)
    click_on "Frame the walls"
    within("#card-drawer") do
      assert_selector ".comment", text: "An early word"
      type_in find("lexxy-editor"), "Half a thought"
      find("summary", text: "+ Blocked by").click
      fill_in "Find a card in this project", with: "hang"
      assert_button "Hang the doors"
      fill_in "New step", with: "Half a step"
      # By script: these fields show only while the form has the focus.
      find_field("new_step_assignee").execute_script("this.value = arguments[0]", members(:teammate).id.to_s)
    end

    using_session(:owner) do
      sign_in members(:owner)
      visit project_card_path(@project, card)
      fill_in_rich_textarea "Add a comment", with: "The lumber is here"
      click_on "Post"
      assert_selector ".comment", text: "The lumber is here"
      card.revise(by: members(:owner), title: "Frame the north walls", description: "<p>Sixteen on center</p>")
      card.add_step(by: members(:owner), title: "Snap the lines")
      steps(:studs).complete!(by: members(:owner))
    end

    within("#card-drawer") do
      assert_selector "h1", text: "Frame the north walls", wait: 10
      assert_selector ".card-description", text: "Sixteen on center"
      assert_selector ".step__title", text: "Snap the lines"
      assert_selector "##{dom_id(steps(:studs))}.step--done"
      assert_selector ".comment", text: "The lumber is here"
      # Times still read in the reader's own words, not the server's.
      assert_selector ".comment time", text: /\A[A-Z][a-z]{2} \d+(, \d+)?\z/

      assert_includes editor_value(find("lexxy-editor")), "Half a thought"
      assert_equal "Half a step", find_field("New step").value
      assert_match "Sam", find_field("new_step_assignee").find("option:checked").text
      assert_equal "hang", find_field("Find a card in this project").value
      assert_button "Hang the doors"
      assert_equal "new_step_title", evaluate_script("document.activeElement.id")
      find_field("New step").send_keys(" more")
      assert_equal "Half a step more", find_field("New step").value
    end
  end

  test "a refresh while Turbo has the drawer's contents out of the page is no error" do
    sign_in members(:person)
    visit project_board_path(@project, @board)
    click_on "Frame the walls"
    assert_selector "#card-drawer h1", text: "Frame the walls"
    errors = page.evaluate_async_script(<<~JS)
      const done = arguments[0], errors = []
      window.addEventListener("error", (event) => errors.push(event.message))
      window.addEventListener("unhandledrejection", (event) => errors.push(String(event.reason)))
      const frame = document.getElementById("card_drawer")
      frame.remove()
      document.dispatchEvent(new Event("turbo:morph"))
      document.querySelector("[data-controller~=card-drawer]").remove()
      setTimeout(() => {
        frame.dispatchEvent(new Event("turbo:frame-load"))
        document.dispatchEvent(new Event("turbo:morph"))
        setTimeout(() => done(errors), 200)
      }, 100)
    JS
    assert_empty errors
  end

  test "an open drawer whose card goes to the trash says so and keeps what was typed" do
    sign_in members(:person)
    visit project_board_path(@project, @board)
    click_on "Frame the walls"
    type_in find("#card-drawer lexxy-editor"), "Half a thought"
    cards(:frame_walls).trash!(by: members(:owner))

    assert_selector "#card-drawer [role='alert']", text: "This card was moved to the trash", wait: 10
    assert_includes editor_value(find("#card-drawer lexxy-editor")), "Half a thought"
    find("#card-drawer").send_keys(:escape)
    assert_no_selector "#card-drawer"
    assert_no_selector ".card-tile", text: "Frame the walls"
  end
end
