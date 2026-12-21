require "application_system_test_case"

# What is next, my assignments, mentions and activity in a browser.
class OverviewTest < ApplicationSystemTestCase
  setup do
    cards(:frame_walls).move_to(columns(:alpha_doing), position: 0, by: members(:teammate))
    perform_enqueued_jobs do
      cards(:frame_walls).comment(by: members(:teammate), body: "<p>Studs are in, #{mention(members(:person))}</p>")
    end
  end

  test "read what is next, follow it to a card, and see what is mine" do
    sign_in members(:person)
    click_on "Next"
    within "#next_#{ActionView::RecordIdentifier.dom_id(projects(:alpha))}" do
      assert_selector ".next-column", text: "Doing 2"
      assert_selector ".next-card", text: /Frame the walls\s*next: Cut the studs/
      click_on "Frame the walls"
    end
    assert_selector "h1", text: "Frame the walls"

    click_on "Mine"
    assert_link "Cut the studs"
    assert_link "Paint the door"

    # Mentions is the inbox's filter (D11), not a place in the dock.
    within("nav.dock__nav") { assert_no_link "Mentions" }
    visit inbox_path
    within(".inbox-filters") { click_on "Mentions" }
    assert_current_path inbox_path(filter: "mentions")
    assert_selector ".inbox-item", text: /Sam Teammate mentioned you in a comment/

    click_on "Activity"
    assert_selector ".event", text: "Sam Teammate commented on Frame the walls: “Studs are in, @Pat Person”"
    assert_selector ".event", text: "Sam Teammate moved Frame the walls to Doing"
  end

  test "the activity page shows local times in words, the absolute date in the title and without script" do
    sign_in members(:person)
    click_on "Activity"
    time = first(".event time[datetime]")
    assert_match(/\AJust now\z|\A\d+m ago\z|\AToday |\AYesterday /, time.text)
    assert_predicate time[:title], :present?
    assert_match(/\A\d{4}-\d{2}-\d{2} \d{2}:\d{2}\z/, time["data-local-time-original"])
  end

  test "the pages across projects fit a phone" do
    page.current_window.resize_to(360, 740)
    sign_in members(:person)
    [ overview_path, assignments_path, assignments_path(group: "due"), mentions_path, activity_path, project_activity_path(projects(:alpha)) ].each do |path|
      visit path
      overflow = page.evaluate_script("document.documentElement.scrollWidth - document.documentElement.clientWidth")
      assert_operator overflow, :<=, 0, "#{path} scrolls sideways"
    end
  end

  test "mine switches between project and due-date grouping and filters by teammate" do
    todos(:paint).update!(due_on: Date.yesterday)
    assert cards(:frame_walls).revise(by: members(:person), assignee_ids: [ members(:teammate).id ], due_on: Date.current)

    sign_in members(:person)
    visit assignments_path
    assert_selector ".segmented__option--active", text: "By project"

    click_on "By due date"
    assert_selector ".segmented__option--active", text: "By due date"
    within "#assignments_due_overdue" do
      assert_link "Paint the door"
    end

    select "Sam Teammate", from: "Workload for"
    assert_selector "h1", text: "Sam Teammate’s assignments"
    assert_selector ".segmented__option--active", text: "By due date"
    within "#assignments_due_today" do
      assert_link "Frame the walls"
    end
  end
end
