require "test_helper"

# The activity feed shows only what its reader can see.
class ActivityTest < ActiveSupport::TestCase
  setup do
    @pat = members(:person)
    @quinn = members(:other)
  end

  test "the combined feed has your projects' events, newest first, and none from others" do
    mine = columns(:alpha_todo).add_card(by: @pat, title: "Mine")
    theirs = columns(:beta_todo).add_card(by: @quinn, title: "Theirs")
    todo = todo_lists(:punch).add_todo(by: @pat, title: "Later one")

    assert_equal [ todo, mine ], Activity.new(@pat).events.map(&:eventable)
    assert_equal [ theirs ], Activity.new(@quinn).events.map(&:eventable)
    assert_equal [ mine, theirs, todo ].to_set, Activity.new(members(:owner)).events.map(&:eventable).to_set
  end

  test "a project's feed has only its own events" do
    columns(:alpha_todo).add_card(by: @pat, title: "Alpha card")
    columns(:beta_todo).add_card(by: @quinn, title: "Beta card")
    feed = Activity.new(members(:owner), project: projects(:alpha))
    assert_equal [ "Alpha card" ], feed.events.map { |event| event.eventable.title }
  end

  test "leaving a project takes its events out of your feed" do
    columns(:alpha_todo).add_card(by: @pat, title: "Before leaving")
    projects(:alpha).remove_member!(@pat, by: members(:teammate))
    assert_empty Activity.new(@pat).events
  end

  test "pages run back by id" do
    6.times { |i| columns(:alpha_todo).add_card(by: @pat, title: "Card #{i}") }
    feed = Activity.new(@pat)
    first = feed.events(limit: 4)
    assert_equal [ "Card 5", "Card 4", "Card 3", "Card 2" ], first.map { |event| event.eventable.title }
    second = feed.events(before: feed.older, limit: 4)
    assert_equal [ "Card 1", "Card 0" ], second.map { |event| event.eventable.title }
    assert_nil feed.older
  end
end
