require "test_helper"

# An optional priority on a card (#66): unset by default, one of urgent, high,
# normal or low when given, cleared by a blank, and refused when anything else.
class CardPriorityTest < ActiveSupport::TestCase
  setup do
    @pat = members(:person)
    @card = cards(:frame_walls)
  end

  test "a card has no priority until someone gives it one" do
    assert_nil @card.priority
    assert_nil @card.priority_label
    assert_nil columns(:alpha_todo).add_card(by: @pat, title: "Sheathing").priority
  end

  test "revise sets each level, normalizes its spelling, and a blank clears it" do
    Card::Priority::NAMES.each do |name|
      assert @card.revise(by: @pat, priority: name)
      assert_equal name, @card.reload.priority
    end
    assert @card.revise(by: @pat, priority: " Urgent ")
    assert_equal "urgent", @card.reload.priority
    assert_equal "Urgent", @card.priority_label

    assert @card.revise(by: @pat, priority: "")
    assert_nil @card.reload.priority
    assert @card.revise(by: @pat, priority: "high")
    assert @card.revise(by: @pat, priority: nil)
    assert_nil @card.reload.priority
  end

  test "anything else is refused and the priority kept" do
    @card.revise(by: @pat, priority: "high")
    assert_not @card.revise(by: @pat, priority: "critical")
    assert_equal [ "Priority must be urgent, high, normal or low" ], @card.errors.full_messages
    assert_equal "high", @card.reload.priority
  end

  test "someone who cannot change the card cannot set its priority" do
    assert_raises(NotAllowed) { @card.revise(by: members(:other), priority: "urgent") }
    assert_nil @card.reload.priority
  end

  test "setting it is recorded in the card's activity" do
    @card.revise(by: @pat, priority: "urgent")
    event = @card.events.order(:id).last
    assert_equal "updated", event.action
    assert_equal "priority", event.detail
  end

  test "ranks put urgent first, unset with normal, low last" do
    assert_equal [ 0, 1, 2, 3 ], Card::Priority::NAMES.map { |name| Card.priority_rank(name) }
    assert_equal Card.priority_rank("normal"), Card.priority_rank(nil)
    assert_equal [ [ "None", "" ], [ "Urgent", "urgent" ], [ "High", "high" ], [ "Normal", "normal" ], [ "Low", "low" ] ], Card.priority_options
  end

  test "a duplicate keeps the priority" do
    @card.revise(by: @pat, priority: "high")
    copy = Card::Transfer.new(card: @card, column: columns(:alpha_doing), by: @pat, mode: "duplicate").call
    assert_equal "high", Card.find(copy.id).priority
  end

  test "the Markdown export names a set priority and leaves out an unset one" do
    assert_no_match(/Priority/, MarkdownExport.new(@card).to_markdown)
    @card.revise(by: @pat, priority: "low")
    assert_includes MarkdownExport.new(@card.reload).to_markdown, "- Priority: Low"
  end
end
