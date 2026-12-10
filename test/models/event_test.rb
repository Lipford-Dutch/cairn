require "test_helper"

# Events are written by the models, in the same transaction as the change, so
# a change made with no controller involved (the HTTP API and MCP endpoint in
# M8, a console) leaves the same trail. Every test here changes records
# directly through their model methods.
class EventTest < ActiveSupport::TestCase
  setup do
    @pat = members(:person)
    @sam = members(:teammate)
  end

  def last_event
    Event.newest_first.first
  end

  test "a card records being added, moved to another column and archived, by the member acting" do
    card = columns(:alpha_todo).add_card(by: @pat, title: "Order lumber")
    assert_equal [ "created", @pat, card, projects(:alpha) ], [ last_event.action, last_event.actor, last_event.eventable, last_event.project ]

    assert_difference -> { Event.count }, 1 do
      card.move_to(columns(:alpha_doing), position: 0, by: @sam)
    end
    assert_equal [ "moved", @sam, "Doing" ], [ last_event.action, last_event.actor, last_event.detail ]

    assert_no_difference -> { Event.count }, "reordering within a column is not news" do
      card.move_to(columns(:alpha_doing), position: 5, by: @sam)
    end

    card.archive!(by: @pat)
    assert_equal [ "archived", @pat ], [ last_event.action, last_event.actor ]
  end

  test "ticking a step is recorded on its card once" do
    step = steps(:studs)
    assert_difference -> { Event.count }, 1 do
      step.complete!(by: @sam)
      step.complete!(by: @sam)
    end
    assert_equal [ "completed_step", cards(:frame_walls), "Cut the studs", @sam ],
      [ last_event.action, last_event.eventable, last_event.detail, last_event.actor ]
  end

  test "a to-do records being added and completed" do
    todo = todo_lists(:punch).add_todo(by: @pat, title: "Caulk the tub")
    assert_equal [ "created", todo, @pat ], [ last_event.action, last_event.eventable, last_event.actor ]
    todo.complete!(by: @sam)
    assert_equal [ "completed", todo, @sam ], [ last_event.action, last_event.eventable, last_event.actor ]
  end

  test "a message or note is recorded when published, never while a draft" do
    assert_no_difference -> { Event.count } do
      @draft = Note.write(project: projects(:alpha), by: @pat, title: "Spec", draft: true)
    end
    assert @draft.revise(by: @pat, publish: true)
    assert_equal [ "published", @draft, @pat ], [ last_event.action, last_event.eventable, last_event.actor ]

    message = Message.write(project: projects(:alpha), by: @sam, title: "Kick off Monday")
    assert_equal [ "published", message, @sam ], [ last_event.action, last_event.eventable, last_event.actor ]
    # An edit is on the pull feed alone.
    assert_no_difference -> { Event.for_people.count } do
      assert message.revise(by: @sam, title: "Kick off Tuesday")
    end
    assert_equal [ "updated", message, @sam ], [ last_event.action, last_event.eventable, last_event.actor ]
  end

  test "a comment is recorded on its item with the start of its text, except on a draft" do
    cards(:frame_walls).comment(by: @sam, body: "<p>Studs are <strong>here</strong></p>")
    assert_equal [ "commented", cards(:frame_walls), @sam, "Studs are here" ],
      [ last_event.action, last_event.eventable, last_event.actor, last_event.detail ]

    assert_no_difference -> { Event.count } do
      messages(:pats_draft).comment(by: @pat, body: "<p>Note to self</p>")
    end
  end

  test "a change that is refused records nothing" do
    assert_no_difference -> { Event.count } do
      assert_raises(NotAllowed) { cards(:frame_walls).move_to(columns(:alpha_doing), position: 0, by: members(:other)) }
      assert_raises(NotAllowed) { steps(:studs).complete!(by: members(:other)) }
      assert_raises(NotAllowed) { todos(:nails).complete!(by: members(:other)) }
    end
  end

  test "deleting an item deletes its events" do
    card = columns(:alpha_todo).add_card(by: @pat, title: "Temporary")
    card.destroy!
    assert_not Event.exists?(eventable: card)
  end
end
