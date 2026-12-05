require "test_helper"

# The models the web forms and the API share are safe against input of the
# wrong shape: an unreadable date is an error that keeps the saved one,
# assignees must be ids, a search ignores malformed filters, and bodies and
# queries are capped.
class InputSafetyTest < ActiveSupport::TestCase
  setup do
    @pat = members(:person)
    @card = cards(:frame_walls)
    @card.update!(due_on: Date.new(2026, 12, 25))
  end

  test "an unreadable due date is an error, and the saved date stays" do
    [ "not-a-date", "2026-02-30", [ "x" ], { a: 1 }, 5 ].each do |value|
      assert_not @card.revise(by: @pat, due_on: value), value.inspect
      assert_match(/Due on/, @card.errors.full_messages.to_sentence)
      assert_equal Date.new(2026, 12, 25), @card.reload.due_on
    end
    assert_not steps(:studs).revise(by: @pat, due_on: "2026-02-30")
    assert_not todos(:paint).revise(by: @pat, due_on: "nope")
    assert_not todo_lists(:punch).add_todo(by: @pat, title: "T", due_on: { a: 1 }).persisted?
    assert_not @card.add_step(by: @pat, title: "S", due_on: [ 1 ]).persisted?

    assert @card.reload.revise(by: @pat, due_on: "")
    assert_nil @card.reload.due_on, "an empty date clears it"
  end

  test "assignees must be given as member ids" do
    [ { a: 1 }, [ [ 1 ] ], [ { "a" => 1 } ], [ "one" ] ].each do |value|
      assert_not @card.revise(by: @pat, assignee_ids: value), value.inspect
      assert_not todos(:paint).revise(by: @pat, assignee_ids: value), value.inspect
    end
    assert @card.revise(by: @pat, assignee_ids: [ @pat.id.to_s ])
  end

  test "search ignores malformed filters and refuses a long query" do
    assert_nothing_raised { Search.new(@pat, "frame", project_id: [ "1" ], kind: [ "card" ]).results }
    assert_nil Search.new(@pat, "frame", project_id: { a: 1 }).project_id
    assert_equal "", Search.new(@pat, [ "frame" ]).query

    long = Search.new(@pat, "x" * (Search::MAX_LENGTH + 1))
    assert_match(/too long/, long.error)
    assert_empty long.results
    assert_nil Search.new(@pat, "x" * Search::MAX_LENGTH).error
  end

  test "comments and message bodies are capped" do
    assert_not @card.comment(by: @pat, body: "<p>#{"x" * (Comment::MAX_LENGTH + 1)}</p>").persisted?
    assert @card.comment(by: @pat, body: "<p>#{"x" * Comment::MAX_LENGTH}</p>").persisted?
    assert_not @card.comment(by: @pat, body: "<p title=\"#{"y" * Comment::MAX_LENGTH * 10}\">short</p>").persisted?,
      "markup is capped too"

    message = Message.write(project: projects(:alpha), by: @pat, title: "Long", body: "<p>#{"x" * (Writing::MAX_LENGTH + 1)}</p>")
    assert_not message.persisted?
    assert_match(/too long/, message.errors.full_messages.to_sentence)
  end

  test "card descriptions and to-do notes are capped as message bodies are" do
    long, longest = "<p>#{"x" * (Writing::MAX_LENGTH + 1)}</p>", "<p>#{"x" * Writing::MAX_LENGTH}</p>"
    assert_not @card.revise(by: @pat, description: long)
    assert_match(/Description is too long/, @card.errors.full_messages.to_sentence)
    assert @card.reload.revise(by: @pat, description: longest)

    todo = todos(:nails)
    assert_not todo.revise(by: @pat, notes: long)
    assert_match(/Notes is too long/, todo.errors.full_messages.to_sentence)
    assert todo.reload.revise(by: @pat, notes: longest)
    assert_not todo_lists(:punch).add_todo(by: @pat, title: "Long", notes: long).persisted?
  end
end
