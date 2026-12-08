require "test_helper"

class CheckInTest < ActiveSupport::TestCase
  setup do
    @alpha = projects(:alpha)
    @pat = members(:person)
    @sam = members(:teammate)
    @quinn = members(:other)
    @agent = members(:pats_agent)
    @alpha.memberships.find_or_create_by!(member: @agent)
  end

  test "scheduler computes next_ask_on for daily, weekdays, weekly, biweekly, and monthly" do
    monday = Date.new(2026, 12, 7) # Monday
    friday = Date.new(2026, 12, 11) # Friday

    daily = CheckIn.new(project: @alpha, created_by: @pat, question: "Daily?", frequency: "daily", ask_time: "09:00", timezone: "UTC")
    assert_equal Date.new(2026, 12, 8), CheckIn::Scheduler.new(daily).next_ask_on(after: monday)

    weekdays = CheckIn.new(project: @alpha, created_by: @pat, question: "Weekdays?", frequency: "weekdays", ask_time: "09:00", timezone: "UTC")
    assert_equal Date.new(2026, 12, 14), CheckIn::Scheduler.new(weekdays).next_ask_on(after: friday)
    assert_equal Date.new(2026, 12, 8), CheckIn::Scheduler.new(weekdays).next_ask_on(after: monday)

    weekly = CheckIn.new(project: @alpha, created_by: @pat, question: "Weekly?", frequency: "weekly", days_of_week: "1,4", ask_time: "09:00", timezone: "UTC")
    assert_equal Date.new(2026, 12, 10), CheckIn::Scheduler.new(weekly).next_ask_on(after: monday)
    assert_equal Date.new(2026, 12, 14), CheckIn::Scheduler.new(weekly).next_ask_on(after: Date.new(2026, 12, 10))

    biweekly_single = CheckIn.new(project: @alpha, created_by: @pat, question: "Biweekly?", frequency: "biweekly", days_of_week: "1", ask_time: "09:00", timezone: "UTC")
    assert_equal Date.new(2026, 12, 21), CheckIn::Scheduler.new(biweekly_single).next_ask_on(after: monday)

    biweekly_multi = CheckIn.new(project: @alpha, created_by: @pat, question: "Biweekly 2?", frequency: "biweekly", days_of_week: "1,4", ask_time: "09:00", timezone: "UTC")
    assert_equal Date.new(2026, 12, 10), CheckIn::Scheduler.new(biweekly_multi).next_ask_on(after: monday)
    assert_equal Date.new(2026, 12, 21), CheckIn::Scheduler.new(biweekly_multi).next_ask_on(after: Date.new(2026, 12, 10))

    monthly = CheckIn.new(project: @alpha, created_by: @pat, question: "Monthly?", frequency: "monthly", ask_time: "09:00", timezone: "UTC")
    assert_equal Date.new(2027, 1, 7), CheckIn::Scheduler.new(monthly).next_ask_on(after: monday)
    assert_equal Date.new(2027, 2, 28), CheckIn::Scheduler.new(monthly).next_ask_on(after: Date.new(2027, 1, 31))
  end

  test "DeliverCheckInsJob notifies active human participants idempotently and skips agents, paused, and archived" do
    due_time = Time.utc(2026, 12, 8, 9, 15, 0)
    check_in = CheckIn.start(
      project: @alpha, by: @pat, question: "What are you working on?",
      frequency: "weekly", days_of_week: "2", ask_time: "09:00", timezone: "UTC",
      participant_ids: [ @pat.id, @sam.id, @agent.id ]
    )
    check_in.update_columns(next_ask_on: Date.new(2026, 12, 8), last_asked_on: nil)

    paused = CheckIn.start(project: @alpha, by: @pat, question: "Paused one?", frequency: "daily", ask_time: "09:00", timezone: "UTC")
    paused.update_columns(paused: true, next_ask_on: Date.new(2026, 12, 8))

    # Before ask_time: nothing delivered.
    assert_equal 0, DeliverCheckInsJob.perform_now(now: Time.utc(2026, 12, 8, 8, 59, 0))
    assert_equal 0, Notification.where(kind: "check_in").count

    # At/after ask_time: notifies Pat and Sam (people), not Builder Bot (agent).
    assert_equal 1, DeliverCheckInsJob.perform_now(now: due_time)
    check_in.reload
    assert_equal Date.new(2026, 12, 8), check_in.last_asked_on
    assert_equal Date.new(2026, 12, 15), check_in.next_ask_on

    notices = Notification.where(kind: "check_in", subject: check_in)
    assert_equal [ @pat.id, @sam.id ].sort, notices.pluck(:member_id).sort

    # Running the job again on the same day never double-notifies.
    assert_equal 0, DeliverCheckInsJob.perform_now(now: Time.utc(2026, 12, 8, 9, 30, 0))
    assert_equal 2, Notification.where(kind: "check_in", subject: check_in).count

    # Even if next_ask_on were reset to today, last_asked_on guard prevents double-notifying.
    check_in.update_columns(next_ask_on: Date.new(2026, 12, 8))
    assert_nil check_in.deliver!(now: Time.utc(2026, 12, 8, 10, 0, 0))
    assert_equal 2, Notification.where(kind: "check_in", subject: check_in).count
  end

  test "participant access allows project people and agents, rejects outsiders and drops removed members" do
    check_in = CheckIn.start(
      project: @alpha, by: @pat, question: "Weekly update?",
      participant_ids: [ @pat.id, @sam.id, @agent.id, @quinn.id ]
    )
    assert_equal [ @agent.id, @pat.id, @sam.id ].sort, check_in.active_participants.map(&:id).sort
    assert_not check_in.participant?(@quinn)

    # Direct invalid participant creation is rejected by validation.
    invalid = check_in.check_in_participants.new(member: @quinn)
    assert_not invalid.valid?

    # Removing Sam from the project removes them from active_participants.
    memberships(:sam_on_alpha).destroy!
    assert_not_includes check_in.active_participants, @sam
    assert_not check_in.participant?(@sam)

    # Non-member cannot create or answer.
    assert_raises(NotAllowed) { CheckIn.start(project: @alpha, by: @quinn, question: "Sneak?") }
    assert_raises(NotAllowed) { check_in.answer(by: @quinn, body: "<p>Sneak</p>") }
  end

  test "answers clean formatted text, support comments, reactions, and search" do
    SearchEntry.rebuild!
    check_in = CheckIn.start(project: @alpha, by: @pat, question: "Progress check?")
    answer = check_in.answer(
      by: @pat,
      body: %(<p>Shipped <strong>telemetry</strong></p><script>alert(1)</script><img src="https://evil.example/x.png">),
      asked_on: Date.new(2026, 12, 8)
    )
    assert answer.persisted?
    assert_not_includes answer.body.body.to_html, "evil.example"

    # Comments and reactions work on answers.
    comment = answer.comment(by: @sam, body: "<p>Nice work!</p>")
    assert comment.persisted?
    assert_equal :added, Reaction.toggle(reactable: answer, by: @sam, emoji: "🎉")

    # Search finds the answer for project members, never for outsiders.
    assert_equal [ answer ], Search.new(@sam, "telemetry").results.map(&:record)
    assert_empty Search.new(@quinn, "telemetry").results

    # Only the author can edit or delete their answer.
    assert_raises(NotAllowed) { answer.revise(by: @sam, body: "<p>Tampered</p>") }
    assert_raises(NotAllowed) { answer.remove(by: @sam) }
    assert answer.revise(by: @pat, body: "<p>Shipped telemetry v2</p>")
  end

  test "archived project refuses creating, revising, pausing, and answering check-ins" do
    archived = projects(:archived)
    assert_raises(NotAllowed) { CheckIn.start(project: archived, by: @pat, question: "No?") }

    check_in = CheckIn.start(project: @alpha, by: @pat, question: "Active?")
    @alpha.archive!(by: @pat)
    assert_raises(NotAllowed) { check_in.answer(by: @pat, body: "<p>Late</p>") }
    assert_raises(NotAllowed) { check_in.pause!(by: @pat) }
    assert_not CheckIn::Scheduler.new(check_in).due?(now: Time.utc(2026, 12, 15, 10, 0, 0))
  end
end
