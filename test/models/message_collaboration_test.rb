require "test_helper"

class MessageCollaborationTest < ActiveSupport::TestCase
  setup do
    @pat = members(:person)
    @sam = members(:teammate)
    @olive = members(:owner)
    @alpha = projects(:alpha)
  end

  test "categories validate against the allow-list and filter via in_category" do
    msg = Message.write(project: @alpha, by: @pat, title: "Ship v0.2", body: "<p>Go</p>", category: "decision")
    assert msg.persisted?
    assert_equal "decision", msg.category
    assert_equal "Decision", msg.category_label
    assert_includes @alpha.messages.in_category("decision"), msg
    assert_not_includes @alpha.messages.in_category("pitch"), msg

    invalid = Message.write(project: @alpha, by: @pat, title: "Bad", body: "<p>No</p>", category: "random")
    assert_not invalid.persisted?
    assert invalid.errors.key?(:category)
  end

  test "publishing defaults to notifying all other active project human members, or specific people, or none" do
    # Default: notifies Sam (Olive is owner, not a membership row on alpha unless added; let's check alpha memberships)
    expected_default = @alpha.members.active.person.where.not(id: @pat.id).to_a

    msg_default = nil
    assert_enqueued_with(job: NotifyPublishedJob) do
      msg_default = Message.write(project: @alpha, by: @pat, title: "Default notify", body: "<p>Hello</p>")
    end
    assert_equal expected_default.size, msg_default.notified_count

    # Specific person
    msg_one = nil
    assert_enqueued_with(job: NotifyPublishedJob) do
      msg_one = Message.write(project: @alpha, by: @pat, title: "Only Sam", body: "<p>Hi</p>", notify_member_ids: [ @sam.id ])
    end
    assert_equal 1, msg_one.notified_count

    # Quiet publish (none)
    msg_quiet = nil
    assert_no_enqueued_jobs(only: NotifyPublishedJob) do
      msg_quiet = Message.write(project: @alpha, by: @pat, title: "Quiet", body: "<p>Shh</p>", notify_member_ids: [])
    end
    assert_equal 0, msg_quiet.notified_count

    # Notifier.published_notices filters to active project people who can see the message
    notices = Notifier.published_notices(msg_one, recipients: [ @sam, @pat, members(:other), members(:removed) ], actor: @pat)
    assert_equal [ @sam ], notices.map(&:member)
  end
end
