require "test_helper"

# Who is told about what (M10). Notifier reads events and mentions; these
# tests make changes through the model methods the web, the HTTP API and the
# MCP endpoint share, then ask Notifier about what was recorded.
class NotifierTest < ActiveSupport::TestCase
  setup do
    @pat = members(:person)
    @sam = members(:teammate)
  end

  def notices_for(source)
    Notifier.new(source).notices.map { |notice| [ notice.member, notice.kind ] }
  end

  def last_event(action)
    Event.where(action: action).order(:id).last
  end

  test "giving someone a card, a to-do or a step tells them" do
    cards(:frame_walls).revise(by: @pat, assignee_ids: [ @sam.id ])
    assert_equal [ [ @sam, "assigned" ] ], notices_for(last_event(:assigned))

    todo = todo_lists(:punch).add_todo(by: @pat, title: "Fix the gate", assignee_ids: [ @sam.id ])
    notice = Notifier.new(last_event(:assigned)).notices.sole
    assert_equal [ @sam, "Fix the gate", "Pat Person assigned this to-do to you" ], [ notice.member, notice.title, notice.body ]
    assert_equal "/projects/#{todo.project.id}/todos/#{todo.id}", notice.path

    step = cards(:frame_walls).add_step(by: @pat, title: "Brace the corners", assignee_id: @sam.id)
    notice = Notifier.new(last_event(:assigned)).notices.sole
    assert_equal [ @sam, "Frame the walls", "Pat Person gave you the step “Brace the corners”" ], [ notice.member, notice.title, notice.body ]

    step.revise(by: @sam, assignee_id: @pat.id)
    assert_equal [ [ @pat, "assigned" ] ], notices_for(last_event(:assigned))
  end

  test "nobody is told about their own action" do
    cards(:frame_walls).revise(by: @pat, assignee_ids: [ @pat.id ])
    assert_equal [], notices_for(last_event(:assigned))

    cards(:pour_footing).comment(by: @pat, body: "<p>I am on it</p>")
    assert_equal [], notices_for(last_event(:commented)), "Pat is assigned to and wrote the card"

    comment = cards(:frame_walls).comment(by: @pat, body: "<p>Note to self #{mention(@pat)}</p>")
    assert_equal [], notices_for(comment.mentions.sole)
  end

  test "keeping an assignee or re-saving a card tells no one again" do
    cards(:pour_footing).revise(by: @sam, title: "Pour the footings", assignee_ids: [ @pat.id ])
    assert_nil last_event(:assigned)
  end

  test "a mention tells the member mentioned, wherever it is written" do
    comment = cards(:frame_walls).comment(by: @pat, body: "<p>Over to you #{mention(@sam)}</p>")
    notice = Notifier.new(comment.mentions.sole).notices.sole
    assert_equal [ @sam, "mentioned", "Pat Person mentioned you in a comment" ], [ notice.member, notice.kind, notice.body ]
    assert_equal "/projects/#{projects(:alpha).id}/cards/#{cards(:frame_walls).id}#comment_#{comment.id}", notice.path

    cards(:hang_doors).revise(by: @pat, description: "<p>Ask #{mention(@sam)}</p>")
    assert_equal [ [ @sam, "mentioned" ] ], notices_for(cards(:hang_doors).mentions.sole)

    doc = Note.write(project: projects(:alpha), by: @pat, title: "Schedule", body: "<p>Ask #{mention(@sam)}</p>")
    assert_equal "Pat Person mentioned you in this doc", Notifier.new(doc.mentions.sole).notices.sole.body
  end

  test "a comment tells the item's assignees and its writer, but not someone it mentions twice over" do
    card = cards(:frame_walls) # written by Pat; Pat also has a step on it
    card.revise(by: @pat, assignee_ids: [ @sam.id ])
    olive = members(:owner)
    card.comment(by: olive, body: "<p>Looks good</p>")
    notices = Notifier.new(last_event(:commented)).notices
    assert_equal [ [ @sam, "commented" ], [ @pat, "commented" ] ].sort_by { |m, _| m.id }, notices.map { |n| [ n.member, n.kind ] }.sort_by { |m, _| m.id }
    assert_equal "Olive Owner commented: Looks good", notices.first.body
    assert_match(/#comment_\d+\z/, notices.first.path)

    card.comment(by: olive, body: "<p>And #{mention(@sam)}</p>")
    assert_equal [ [ @pat, "commented" ] ], notices_for(last_event(:commented)), "Sam hears about it as a mention"
  end

  test "a comment on a message tells its author" do
    messages(:rules).comment(by: @pat, body: "<p>Read them</p>")
    assert_equal [ [ @sam, "commented" ] ], notices_for(last_event(:commented))
  end

  test "an agent is never told: not when given a card, mentioned or commented near" do
    agent = members(:pats_agent)
    projects(:alpha).memberships.create!(member: agent)
    card = cards(:frame_walls)

    card.revise(by: @pat, assignee_ids: [ agent.id ])
    assert_equal agent, last_event(:assigned).assignee
    assert_equal [], notices_for(last_event(:assigned))

    comment = card.comment(by: @sam, body: "<p>Over to #{mention(agent)}</p>")
    assert_equal agent, comment.mentions.sole.member
    assert_equal [], notices_for(comment.mentions.sole)
    assert_not_includes Notifier.new(last_event(:commented)).notices.map(&:member), agent
  end

  test "what an agent does tells the people it concerns, naming the agent and its owner" do
    agent = members(:pats_agent)
    projects(:alpha).memberships.create!(member: agent)
    cards(:frame_walls).revise(by: agent, assignee_ids: [ @sam.id ])
    notice = Notifier.new(last_event(:assigned)).notices.sole
    assert_equal [ @sam, "#{agent.name} (Pat Person's agent) assigned this card to you" ], [ notice.member, notice.body ]
  end

  test "removed members and members who can no longer see the item are not told" do
    cards(:frame_walls).revise(by: @pat, assignee_ids: [ @sam.id ])
    event = last_event(:assigned)

    memberships(:sam_on_alpha).destroy
    assert_equal [], notices_for(event), "Sam is off the project now"

    rory = members(:removed)
    cards(:hang_doors).comment(by: @pat, body: "<p>Hi</p>")
    Event.where(action: "commented").last.update_columns(actor_id: @sam.id)
    CardAssignment.create!(card: cards(:hang_doors), member: rory)
    assert_not_includes Notifier.new(last_event(:commented)).notices.map(&:member), rory
  end

  test "only events and mentions someone may be told about queue a job" do
    assert_enqueued_with(job: NotifyJob) { cards(:frame_walls).revise(by: @pat, assignee_ids: [ @sam.id ]) }
    assert_no_enqueued_jobs(only: NotifyJob) { cards(:frame_walls).move_to(columns(:alpha_doing), position: 0, by: @pat) }
    assert_enqueued_with(job: NotifyJob) { cards(:hang_doors).comment(by: @pat, body: "<p>x</p>") }
  end

  test "an assignment shows in the activity feed" do
    cards(:frame_walls).revise(by: @pat, assignee_ids: [ @sam.id ])
    event = last_event(:assigned)
    assert_equal [ @pat, @sam, cards(:frame_walls), nil ], [ event.actor, event.assignee, event.eventable, event.detail ]
  end
end
