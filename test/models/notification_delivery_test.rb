require "test_helper"

# Notifications as sent (M10): push to a local fake push service, which
# decrypts what it gets with the browser's keys, and email to a local fake
# SMTP server. Every change goes through the model methods, then the queued
# jobs run.
class NotificationDeliveryTest < ActiveSupport::TestCase
  setup do
    @pat = members(:person)
    @sam = members(:teammate)
    @push = FakePushService.start
    @smtp = FakeSmtpServer.start
    @sam_phone = @push.browser("sam-phone")
    @pat_laptop = @push.browser("pat-laptop")
    @sam_device = turn_on_push(@sam, @sam_phone)
    @pat_device = turn_on_push(@pat, @pat_laptop)
  end

  teardown do
    @push.stop
    @smtp.stop
  end

  test "an assignment is pushed to the assignee's device, encrypted and signed with this install's keys" do
    card = cards(:frame_walls)
    perform_enqueued_jobs { card.revise(by: @pat, assignee_ids: [ @sam.id ]) }

    assert_equal [ { "title" => "Frame the walls", "body" => "Pat Person assigned this card to you",
      "path" => "/projects/#{card.project.id}/cards/#{card.id}", "tag" => "/projects/#{card.project.id}/cards/#{card.id}" } ],
      pushes_to(@push, "sam-phone", @sam_phone)
    assert_empty @push.requests_to("pat-laptop"), "nothing is sent for your own action"

    request = @push.requests_to("sam-phone").sole
    assert_equal "aes128gcm", request.headers["content-encoding"]
    token, key = request.headers["authorization"].match(/\Avapid t=([^,]+),k=(.+)\z/).captures
    assert_equal Cairn::Vapid.public_key.delete("="), key
    vapid = WebPush::VapidKey.from_keys(Cairn::Vapid.public_key, Cairn::Vapid.details[:private_key])
    claims, = JWT.decode(token, vapid.curve, true, algorithm: "ES256")
    assert_equal "http://127.0.0.1", claims["aud"]
    assert_not_nil @sam_device.reload.last_sent_at
  end

  test "a mention and a comment each reach the right person and nobody else" do
    perform_enqueued_jobs do
      cards(:pour_footing).comment(by: @sam, body: "<p>Ready #{mention(@pat)}</p>")
    end
    pushes = pushes_to(@push, "pat-laptop", @pat_laptop)
    assert_equal [ "Sam Teammate mentioned you in a comment" ], pushes.map { |push| push["body"] }, "one push, not a mention and a comment"
    assert_empty @push.requests_to("sam-phone")
  end

  test "a subscription the push service reports as gone is removed; one that is busy is tried again" do
    @push.answer("sam-phone", 410)
    perform_enqueued_jobs { cards(:frame_walls).revise(by: @pat, assignee_ids: [ @sam.id ]) }
    assert_equal 1, @push.requests_to("sam-phone").size
    assert_not PushSubscription.exists?(@sam_device.id), "expired"

    lost = turn_on_push(@sam, @push.browser("sam-tablet"))
    @push.answer("sam-tablet", 404)
    perform_enqueued_jobs { todo_lists(:punch).add_todo(by: @pat, title: "Gone", assignee_ids: [ @sam.id ]) }
    assert_not PushSubscription.exists?(lost.id), "unknown to the push service"

    busy = turn_on_push(@sam, @push.browser("sam-desk"))
    @push.answer("sam-desk", 503)
    perform_enqueued_jobs(only: NotifyJob) { todo_lists(:punch).add_todo(by: @pat, title: "Busy", assignee_ids: [ @sam.id ]) }
    assert_enqueued_with(job: PushJob) { perform_enqueued_jobs(only: PushJob) }
    assert PushSubscription.exists?(busy.id)
  end

  test "email for several events close together is one email, to the right person" do
    with_env(@smtp.env) do
      perform_enqueued_jobs(only: NotifyJob) do
        cards(:frame_walls).revise(by: @pat, assignee_ids: [ @sam.id ])
        todo_lists(:punch).add_todo(by: @pat, title: "Fix the gate", assignee_ids: [ @sam.id ])
        messages(:rules).comment(by: @pat, body: "<p>Read them</p>")
      end
      assert_equal 1, enqueued_jobs.count { |job| job["job_class"] == "EmailBatchJob" }, "one batch for Sam"
      assert_equal 3, @sam.notifications.email_pending.count
      assert_empty @smtp.messages, "email waits for the batch"

      perform_enqueued_jobs(only: EmailBatchJob)
    end

    message = @smtp.messages.sole
    assert_equal [ "sam@example.com" ], message.to
    assert_equal "cairn@example.test", message.from
    mail = message.mail
    assert_equal "3 updates in Cairn", mail.subject
    text = mail.text_part.decoded
    assert_includes text, "Pat Person assigned this card to you"
    assert_includes text, "Pat Person assigned this to-do to you"
    assert_includes text, "Pat Person commented: Read them"
    assert_includes text, "http://localhost:3000/projects/#{projects(:alpha).id}/cards/#{cards(:frame_walls).id}"
    assert_equal 0, @sam.notifications.email_pending.count
  end

  test "with no mail server set, email is off and nothing errors" do
    with_env("CAIRN_SMTP_HOST" => nil) do
      perform_enqueued_jobs { cards(:frame_walls).revise(by: @pat, assignee_ids: [ @sam.id ]) }
    end
    assert_equal 1, @push.requests_to("sam-phone").size
    assert_equal 0, Notification.email_pending.count
    assert_empty @smtp.messages
  end

  test "each member chooses push, email or neither for each kind" do
    NotificationPreference.choose(@sam, "assigned" => { "push" => "0", "email" => "1" }, "mentioned" => { "push" => "0", "email" => "0" })
    with_env(@smtp.env) do
      perform_enqueued_jobs do
        cards(:frame_walls).revise(by: @pat, assignee_ids: [ @sam.id ])
        cards(:hang_doors).comment(by: @pat, body: "<p>Hey #{mention(@sam)}</p>")
      end
    end
    assert_empty @push.requests_to("sam-phone")
    assert_equal [ "Frame the walls: Pat Person assigned this card to you" ], @smtp.messages.map { |m| m.mail.subject }
    # A kind turned off for push and email still lands in the in-app inbox (v0.2), sent nowhere else.
    assert_equal [ [ "assigned", false ], [ "mentioned", false ] ], @sam.notifications.order(:id).pluck(:kind, :email_pending)
  end

  test "agents get neither push nor email, and cannot turn push on" do
    agent = members(:pats_agent)
    projects(:alpha).memberships.create!(member: agent)
    with_env(@smtp.env) do
      perform_enqueued_jobs do
        cards(:frame_walls).revise(by: @pat, assignee_ids: [ agent.id ])
        cards(:hang_doors).comment(by: @pat, body: "<p>For #{mention(agent)}</p>")
        cards(:frame_walls).comment(by: @sam, body: "<p>On the card the agent is assigned to</p>")
      end
    end
    assert_equal 1, @push.requests_to("pat-laptop").size, "Pat, who wrote the card, hears of Sam's comment"
    assert_empty @push.requests.reject { |request| request.path == "/push/pat-laptop" }
    assert_equal [ [ "pat@example.com" ] ], @smtp.messages.map(&:to)
    assert_empty Notification.where(member: agent)

    session = Session.new(member: agent)
    assert_raises(NotAllowed) do
      PushSubscription.register(session: session, endpoint: @push.url("agent"), p256dh: @sam_phone.p256dh, auth: @sam_phone.auth)
    end
  end

  test "send a test pushes to every device and emails" do
    turn_on_push(@sam, @push.browser("sam-laptop"))
    sent = with_env(@smtp.env) { perform_enqueued_jobs { Notification.send_test(@sam) } }
    assert_equal({ devices: 2, email: true }, sent)
    assert_equal 1, @push.requests_to("sam-laptop").size
    assert_equal "Test notification. Push works on this device.", pushes_to(@push, "sam-phone", @sam_phone).sole["body"]
    assert_equal [ [ "sam@example.com" ] ], @smtp.messages.map(&:to)
    assert_equal "Test email from Cairn", @smtp.messages.sole.mail.subject
  end

  test "someone taken off the project after the event, before the send, is told nothing" do
    with_env(@smtp.env) do
      perform_enqueued_jobs(only: NotifyJob) { cards(:frame_walls).revise(by: @pat, assignee_ids: [ @sam.id ]) }
      assert_equal 1, @sam.notifications.email_pending.count, "Sam could see the card when it was given to him"

      memberships(:sam_on_alpha).destroy
      perform_enqueued_jobs
    end
    assert_empty @push.requests_to("sam-phone")
    assert_empty @smtp.messages
    assert_equal 0, @sam.notifications.email_pending.count, "the waiting email is dropped, not kept for later"
  end

  test "an item deleted before the send tells no one about it" do
    card = cards(:hang_doors)
    with_env(@smtp.env) do
      perform_enqueued_jobs(only: NotifyJob) { card.revise(by: @pat, assignee_ids: [ @sam.id ]) }
      card.destroy!
      perform_enqueued_jobs
    end
    assert_empty @push.requests_to("sam-phone")
    assert_empty @smtp.messages
  end

  test "a comment on a draft tells no one but its author, even with a mention in it" do
    draft = messages(:pats_draft)
    with_env(@smtp.env) do
      perform_enqueued_jobs { draft.comment(by: @pat, body: "<p>Thoughts #{mention(@sam)}</p>") }
      assert_empty Mention.where(member: @sam)

      # A mention row written anyway (by a bug, say) still reaches no one who cannot see the draft.
      comment = draft.comments.last
      perform_enqueued_jobs { Mention.create!(source: comment, project: draft.project, member: @sam, mentioned_by: @pat) }
    end
    assert_empty @push.requests
    assert_empty @smtp.messages
    assert_equal 0, Notification.count
  end

  test "signing out of the session that turned push on stops push to that device" do
    @sam_device.session.destroy
    assert_not PushSubscription.exists?(@sam_device.id)
  end
end
