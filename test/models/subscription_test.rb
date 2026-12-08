require "test_helper"

class SubscriptionTest < ActiveSupport::TestCase
  setup do
    @pat = members(:person)
    @sam = members(:teammate)
    @olive = members(:owner)
    @other = members(:other)
    @card = cards(:frame_walls)
    @message = messages(:rules)
  end

  test "muting an item suppresses comment notifications for its author or assignee" do
    # Sam authored messages(:rules), so normally Pat commenting notifies Sam.
    Subscription.toggle(subscribable: @message, by: @sam, subscribed: false)
    assert_not @message.subscribed_by?(@sam)

    @message.comment(by: @pat, body: "<p>Update without pinging Sam</p>")
    event = Event.where(action: "commented").order(:id).last
    assert_not_includes Notifier.new(event).notices.map(&:member), @sam
  end

  test "explicitly subscribing to an item delivers comment notifications without an @mention" do
    # Olive is not assigned to or author of messages(:rules).
    assert_not @message.subscribed_by?(@olive)
    Subscription.toggle(subscribable: @message, by: @olive, subscribed: true)
    assert @message.subscribed_by?(@olive)

    @message.comment(by: @pat, body: "<p>Subtle update</p>")
    event = Event.where(action: "commented").order(:id).last
    assert_includes Notifier.new(event).notices.map(&:member), @olive
  end

  test "enforces Access#see? and refuses agents and non-project members" do
    projects(:alpha).memberships.create!(member: members(:pats_agent))

    assert_raises(NotAllowed) { Subscription.toggle(subscribable: @card, by: @other) }
    assert_raises(NotAllowed) { Subscription.toggle(subscribable: @card, by: members(:pats_agent)) }
    assert_raises(NotAllowed) { Subscription.toggle(subscribable: messages(:pats_draft), by: @sam) }
  end
end
