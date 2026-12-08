require "test_helper"
require "socket"

# Outbound webhooks (v0.4): only public http(s) addresses, only known events,
# deliveries signed with the webhook's secret and queued from activity.
class WebhookTest < ActiveSupport::TestCase
  setup do
    @alpha = projects(:alpha)
    @pat = members(:person)
  end

  def with_local_webhooks
    before = ENV["CAIRN_ALLOW_LOCAL_WEBHOOKS"]
    ENV["CAIRN_ALLOW_LOCAL_WEBHOOKS"] = "1"
    yield
  ensure
    ENV["CAIRN_ALLOW_LOCAL_WEBHOOKS"] = before
  end

  test "an address must be http or https and not on this machine or a private network" do
    [ "ftp://example.com/hook", "file:///etc/passwd", "javascript:alert(1)", "http://localhost:3000/hook",
      "http://127.0.0.1/hook", "http://10.1.2.3/hook", "http://192.168.1.10/hook", "http://169.254.169.254/latest/meta-data",
      "http://[::1]/hook", "http://0.0.0.0/", "http://2130706433/", "http://0x7f000001/", "http://user:pass@example.com/",
      "http://metadata.google.internal/", "http://[::ffff:127.0.0.1]/", "http://printer.local/" ].each do |url|
      webhook, secret = Webhook.add(project: @alpha, by: @pat, url: url, events: [ "card.moved" ])
      assert_not webhook.persisted?, url
      assert_nil secret
    end
    webhook, secret = Webhook.add(project: @alpha, by: @pat, url: "https://techat.example.org/hooks/cairn", events: [ "card.moved" ])
    assert webhook.persisted?
    assert_match(/\Awhsec_[0-9a-f]{64}\z/, secret)
  end

  test "events must be known, and at least one" do
    assert_not Webhook.add(project: @alpha, by: @pat, url: "https://example.com/h", events: []).first.persisted?
    assert_not Webhook.add(project: @alpha, by: @pat, url: "https://example.com/h", events: [ "card.deleted" ]).first.persisted?
  end

  test "only someone who may change the project adds one" do
    assert_raises(NotAllowed) { Webhook.add(project: projects(:beta), by: @pat, url: "https://example.com/h", events: [ "card.moved" ]) }
  end

  test "activity the webhook asked for is queued for delivery, and nothing else" do
    webhook, = Webhook.add(project: @alpha, by: @pat, url: "https://example.com/h", events: [ "card.moved", "todo.completed" ])
    assert_enqueued_with(job: DeliverWebhookJob) do
      cards(:frame_walls).move_to(columns(:alpha_doing), position: 0, by: @pat)
    end
    job = enqueued_jobs.last
    assert_equal "card.moved", job[:args][1]
    assert_no_enqueued_jobs(only: DeliverWebhookJob) do
      columns(:alpha_todo).add_card(by: @pat, title: "New")
    end
    webhook.update!(active: false)
    assert_no_enqueued_jobs(only: DeliverWebhookJob) do
      cards(:hang_doors).move_to(columns(:alpha_doing), position: 0, by: @pat)
    end
  end

  test "a closed vote is sent as vote.completed" do
    Webhook.add(project: @alpha, by: @pat, url: "https://example.com/h", events: [ "vote.completed" ])
    vote = Vote.open_for(cards(:frame_walls), by: @pat)
    assert_enqueued_with(job: DeliverWebhookJob) { vote.close!(by: @pat) }
    assert_equal "vote.completed", enqueued_jobs.last[:args][1]
  end

  test "a delivery to a private address is refused when it is sent, even if the name resolved there later" do
    webhook, = Webhook.add(project: @alpha, by: @pat, url: "https://example.com/h", events: [ "card.moved" ])
    webhook.update_column(:url, "http://127.0.0.1:9/hook")
    DeliverWebhookJob.perform_now(webhook, "card.moved", { event: "card.moved" })
    assert_match(/Refused/, webhook.reload.last_error)
    assert_nil webhook.last_status_code
  end

  test "a delivery is signed with the secret and names its event" do
    server = TCPServer.new("127.0.0.1", 0)
    port = server.addr[1]
    received = {}
    thread = Thread.new do
      client = server.accept
      headers = {}
      while (line = client.gets) && line != "\r\n"
        name, value = line.split(":", 2)
        headers[name.downcase] = value.to_s.strip if value
      end
      received[:headers] = headers
      received[:body] = client.read(headers["content-length"].to_i)
      client.write("HTTP/1.1 204 No Content\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
      client.close
    end

    with_local_webhooks do
      webhook, secret = Webhook.add(project: @alpha, by: @pat, url: "http://127.0.0.1:#{port}/hook", events: [ "card.moved" ])
      DeliverWebhookJob.perform_now(webhook, "card.moved", webhook.payload("card.moved", item: { id: 1 }))
      thread.join(5)
      assert_equal "card.moved", received[:headers]["x-cairn-event"]
      assert_equal "sha256=" + OpenSSL::HMAC.hexdigest("SHA256", secret, received[:body]), received[:headers]["x-cairn-signature-256"]
      assert_equal "card.moved", JSON.parse(received[:body])["event"]
      assert_equal 204, webhook.reload.last_status_code
      assert webhook.healthy?
    end
  ensure
    server&.close
    thread&.kill
  end

  test "rotating makes a new secret" do
    webhook, secret = Webhook.add(project: @alpha, by: @pat, url: "https://example.com/h", events: [ "card.moved" ])
    assert_not_equal secret, webhook.rotate_secret!(by: @pat)
  end
end
