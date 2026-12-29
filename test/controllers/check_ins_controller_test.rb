require "test_helper"

class CheckInsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @alpha = projects(:alpha)
    @pat = members(:person)
    @sam = members(:teammate)
    @agent = members(:pats_agent)
    @alpha.memberships.find_or_create_by!(member: @agent)
    sign_in_as @pat
  end

  test "a date that is not one shows the latest round, and is refused for an answer, which keeps the one there" do
    check_in = CheckIn.start(project: @alpha, by: @pat, question: "Progress?", frequency: "weekly", days_of_week: "1",
      ask_time: "09:00", timezone: "UTC", participant_ids: [ @pat.id ])
    long = "2026-12-24#{"0" * 200}"
    get project_check_in_path(@alpha, check_in), params: { before: long }
    assert_response :success

    post project_check_in_answers_path(@alpha, check_in), params: { check_in_answer: { body: "<p>Mine</p>", asked_on: "" } }
    assert_equal check_in.current_asked_on, check_in.answers.sole.asked_on
    [ long, "nonsense", "2026-02-31", [ "2026-12-24" ], [ "" ], { day: "2026-12-24" }, [ { day: "x" } ] ].each do |date|
      post project_check_in_answers_path(@alpha, check_in), params: { check_in_answer: { body: "<p>Other</p>", asked_on: date } }
      assert_redirected_to project_check_in_path(@alpha, check_in)
      assert_match(/its date is not one/, flash[:alert])
      assert_equal "Mine", check_in.answers.sole.body.to_plain_text, date.inspect
    end
    [ [], {}, 20261224, false ].each do |date|
      post project_check_in_answers_path(@alpha, check_in), params: { check_in_answer: { body: "<p>Other</p>", asked_on: date } }, as: :json
      assert_equal "Mine", check_in.answers.sole.body.to_plain_text, "#{date.inspect} as JSON"
    end
  end

  test "creates, lists, shows, edits, pauses, resumes, and deletes a check-in" do
    get project_check_ins_path(@alpha)
    assert_response :success
    assert_select "a", text: "New check-in"

    assert_difference -> { @alpha.check_ins.count }, 1 do
      post project_check_ins_path(@alpha), params: {
        check_in: {
          question: "What are you working on this week?",
          frequency: "weekly",
          days_of_week: [ "", "1" ],
          ask_time: "09:00",
          timezone: "UTC",
          participant_ids: [ "", @pat.id.to_s, @sam.id.to_s, @agent.id.to_s ]
        }
      }
    end
    check_in = @alpha.check_ins.order(:id).last
    assert_redirected_to project_check_in_path(@alpha, check_in)

    get project_check_ins_path(@alpha)
    assert_response :success
    assert_select ".check-in-row__question", text: "What are you working on this week?"
    assert_match(/Every Mon at 09:00/, response.body)

    get project_check_in_path(@alpha, check_in)
    assert_response :success
    assert_select "#check-in-prompt"
    assert_select ".chip--agent", text: /Builder Bot/

    patch project_check_in_path(@alpha, check_in), params: {
      check_in: {
        question: "What shipped this week?",
        frequency: "weekdays",
        days_of_week: [ "" ],
        ask_time: "16:30",
        timezone: "UTC",
        participant_ids: [ "", @pat.id.to_s, @agent.id.to_s ]
      }
    }
    assert_redirected_to project_check_in_path(@alpha, check_in)
    assert_equal "What shipped this week?", check_in.reload.question

    post pause_project_check_in_path(@alpha, check_in)
    assert_redirected_to project_check_in_path(@alpha, check_in)
    assert check_in.reload.paused?

    delete pause_project_check_in_path(@alpha, check_in)
    assert_redirected_to project_check_in_path(@alpha, check_in)
    assert_not check_in.reload.paused?

    delete project_check_in_path(@alpha, check_in)
    assert_redirected_to project_check_ins_path(@alpha)
    assert_not CheckIn.exists?(check_in.id)
  end

  test "a check-in page shows its last eight rounds, and Earlier the ones before" do
    check_in = CheckIn.start(project: @alpha, by: @pat, question: "Blockers?", frequency: "daily")
    dates = (1..10).map { |n| Date.new(2026, 11, n) }
    dates.each { |date| check_in.answer(by: @pat, body: "<p>Round #{date.day}</p>", asked_on: date) }

    get project_check_in_path(@alpha, check_in)
    shown = css_select(".check-in-round").map { |round| round["id"] }
    assert_equal dates.last(8).reverse.map { |date| "round-#{date.iso8601}" }, shown
    assert_select "a#check-in-earlier[href=?]", project_check_in_path(@alpha, check_in, before: dates[2].iso8601)

    get project_check_in_path(@alpha, check_in, before: dates[2].iso8601)
    assert_equal [ "round-2026-11-02", "round-2026-11-01" ], css_select(".check-in-round").map { |round| round["id"] }
    assert_select "a#check-in-earlier", 0
    assert_select "a", text: "Latest"

    get project_check_in_path(@alpha, check_in, before: "not a date")
    assert_select ".check-in-round", 8
  end

  test "new check-ins offer the install's zone and a day of the month" do
    get new_project_check_in_path(@alpha)
    assert_select "select#check_in_timezone option[selected]", CheckIn.default_timezone
    assert_select "select#check_in_day_of_month option", 32
    post project_check_ins_path(@alpha), params: { check_in: { question: "Invoices?", frequency: "monthly", day_of_month: "31",
      ask_time: "09:00", timezone: "UTC", days_of_week: [ "" ], participant_ids: [ "", @pat.id.to_s ] } }
    assert_equal 31, @alpha.check_ins.order(:id).last.day_of_month
  end

  test "posts, edits, reacts to, comments on, and deletes a check-in answer" do
    check_in = CheckIn.start(project: @alpha, by: @pat, question: "Daily standup?")
    date = Date.new(2026, 12, 8)

    assert_difference -> { check_in.answers.count }, 1 do
      post project_check_in_answers_path(@alpha, check_in), params: {
        check_in_answer: { asked_on: date.iso8601, body: "<p>Finished migrations.</p>" }
      }
    end
    answer = check_in.answers.last
    assert_redirected_to project_check_in_path(@alpha, check_in, anchor: dom_id(answer))

    # React and comment as Sam.
    sign_in_as @sam
    post project_check_in_answer_reaction_path(@alpha, answer), params: { emoji: "🚀" }
    assert_redirected_to project_check_in_path(@alpha, check_in, anchor: dom_id(answer))
    assert_equal 1, answer.reactions.count

    post project_check_in_answer_comments_path(@alpha, answer), params: { comment: { body: "<p>Awesome!</p>" } }
    comment = answer.comments.last
    assert_redirected_to project_check_in_path(@alpha, check_in, anchor: dom_id(comment))

    # Sam cannot edit or delete Pat's answer.
    get edit_project_check_in_answer_path(@alpha, check_in, answer)
    assert_response :forbidden
    delete project_check_in_answer_path(@alpha, check_in, answer)
    assert_response :forbidden

    # Pat can edit and delete their own answer.
    sign_in_as @pat
    patch project_check_in_answer_path(@alpha, check_in, answer), params: {
      check_in_answer: { body: "<p>Finished migrations and tests.</p>" }
    }
    assert_redirected_to project_check_in_path(@alpha, check_in, anchor: dom_id(answer))
    assert_match(/Finished migrations and tests/, answer.reload.body.to_plain_text)

    delete project_check_in_answer_path(@alpha, check_in, answer)
    assert_redirected_to project_check_in_path(@alpha, check_in)
    assert_not CheckInAnswer.exists?(answer.id)
  end
end
