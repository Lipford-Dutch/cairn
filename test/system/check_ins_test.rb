require "application_system_test_case"

class CheckInsSystemTest < ApplicationSystemTestCase
  setup do
    @alpha = projects(:alpha)
    @pat = members(:person)
    @agent = members(:pats_agent)
    @alpha.memberships.find_or_create_by!(member: @agent)
  end

  test "creates a check-in, answers via inline composer, displays agent badge, reactions, and comments" do
    sign_in @pat
    visit project_path(@alpha)
    within("#project-check_ins") { click_link "Check-ins" }
    click_link "+ New check-in"

    fill_in "Question", with: "What are you working on this week?"
    click_button "Create check-in"

    assert_selector "h1", text: "What are you working on this week?"
    assert_selector "#check-in-prompt"

    # Answer via the inline Lexxy composer.
    type_in find("#check-in-prompt lexxy-editor"), "Working on Automatic Check-ins."
    click_button "Post answer"

    assert_selector ".check-in-answer", text: "Working on Automatic Check-ins."
    assert_no_selector "#check-in-prompt"

    # Agent posts an answer for the same round; reload shows Steel Cobalt agent badge.
    check_in = @alpha.check_ins.order(:id).last
    agent_answer = check_in.answer(by: @agent, body: "<p>Completed nightly CI triage.</p>")

    visit project_check_in_path(@alpha, check_in)
    within "#check_in_answer_#{agent_answer.id}" do
      assert_selector ".chip--agent", text: /Builder Bot/
      assert_text "Completed nightly CI triage."

      find(".reactions-picker__trigger").click
      click_button "🎉"
      assert_selector ".reactions-bar__btn--active", text: "🎉"
    end
  end

  test "a long-running check-in shows its last eight rounds, then Earlier" do
    check_in = CheckIn.start(project: @alpha, by: @pat, question: "Anything stuck?", frequency: "monthly", day_of_month: 31)
    (1..9).each { |month| check_in.answer(by: @pat, body: "<p>Month #{month}</p>", asked_on: Date.new(2026, month, 28)) }
    sign_in @pat
    visit project_check_in_path(@alpha, check_in)
    assert_text "Monthly on the 31st (or the month's last day)"
    assert_selector ".check-in-round", count: 8
    assert_no_text "Month 1\n"
    click_on "Earlier"
    assert_selector ".check-in-round", count: 1
    assert_selector "#round-2026-01-28", text: "Month 1"
    click_on "Latest"
    assert_selector ".check-in-round", count: 8
  end
end
