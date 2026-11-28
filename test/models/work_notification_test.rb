require "test_helper"

# Work you asked an agent for (M9) tells you when it finishes or fails (M10),
# by the push and email you chose; cancelled work tells no one. Requests move
# through the same model methods the connector API calls.
class WorkNotificationTest < ActiveSupport::TestCase
  setup do
    @pat = members(:person)
    @agent = members(:pats_agent)
    @card = cards(:frame_walls)
    @push = FakePushService.start
    @smtp = FakeSmtpServer.start
    @pat_phone = @push.browser("pat-phone")
    turn_on_push(@pat, @pat_phone)
  end

  teardown do
    @push.stop
    @smtp.stop
  end

  # Asks Pat's agent to work on the card, hands it to a connector and starts it.
  def started_request
    request = assign_agent(@card)
    WorkRequest.hand_out([ @agent.id ])
    request.reload.start!(claim: request.claim)
    request
  end

  # Makes the change, then runs every job it queued, the email batch included.
  def send_everything(&change)
    with_env(@smtp.env) do
      perform_enqueued_jobs(&change)
      perform_enqueued_jobs
    end
  end

  test "finished work tells whoever asked, by push and email, with a link to the item" do
    request = started_request
    send_everything { request.finish!(0, claim: request.claim) }

    path = "/projects/#{@card.project.id}/cards/#{@card.id}"
    assert_equal [ { "title" => "Frame the walls", "body" => "#{@agent.display_name} finished the work you asked for", "path" => path, "tag" => path } ],
      pushes_to(@push, "pat-phone", @pat_phone)
    mail = @smtp.messages.sole
    assert_equal [ "pat@example.com" ], mail.to
    assert_includes mail.mail.text_part.decoded, "http://localhost:3000#{path}"
    assert_equal [ "work" ], @pat.notifications.pluck(:kind)
  end

  test "failed work tells whoever asked, with the reason" do
    request = started_request
    send_everything { request.finish!(3, claim: request.claim) }
    assert_equal [ "#{@agent.display_name} could not finish the work you asked for: ended with exit status 3" ],
      pushes_to(@push, "pat-phone", @pat_phone).map { |push| push["body"] }
  end

  test "work asked for by someone else tells them, not the agent's owner" do
    sam = members(:teammate)
    @agent.allow_to_start!(sam, by: @pat)
    sam_phone = @push.browser("sam-phone")
    turn_on_push(sam, sam_phone)
    request = assign_agent(@card, by: sam)
    assert_equal sam, request.requested_by
    WorkRequest.hand_out([ @agent.id ])
    request.reload.start!(claim: request.claim)
    send_everything { request.finish!(0, claim: request.claim) }
    assert_equal 1, @push.requests_to("sam-phone").size
    assert_empty @push.requests_to("pat-phone")
  end

  test "cancelled, queued and started work tell no one" do
    send_everything { started_request.cancel!(by: @pat) }
    assert_empty @push.requests
    assert_empty @smtp.messages
    assert_equal 0, Notification.count
  end

  test "the choice for work is the member's own" do
    NotificationPreference.choose(@pat, "work" => { "push" => "0", "email" => "1" })
    request = started_request
    send_everything { request.finish!(0, claim: request.claim) }
    assert_empty @push.requests
    assert_equal 1, @smtp.messages.size
  end
end
