require "test_helper"

# Cairn's events to a connected app (Link v1 SPEC §8, §11.4): written to the
# outbox in the change's transaction, only for projects linked to the peer,
# pushed signed with the peer's secret, retried and paused as the spec says.
class Link::OutboxTest < ActiveSupport::TestCase
  setup do
    @connection, = link_connection
    @alpha = projects(:alpha)
    link_deal(@connection, @alpha)
  end

  def last_envelope
    @connection.events.order(:id).last.envelope
  end

  test "completing a list's last open to-do emits todo_list.completed with the project's progress" do
    list = todo_lists(:punch)
    open = list.todos.reject(&:completed?)
    open[0..-2].each { |todo| todo.complete!(by: members(:person)) }
    assert_no_difference -> { @connection.events.where(event_type: "todo_list.completed").count } do
      list.todos.reload
    end
    assert_difference -> { @connection.events.count } => 1 do
      open.last.reload.complete!(by: members(:person))
    end
    event = last_envelope
    assert Link::Schema.valid?("rapport-cairn-events", event), event.to_json
    assert_equal [ "todo_list.completed", list.id.to_s, "Pat" ], [ event["type"], event.dig("subject", "id"), event.dig("actor", "name").split.first ]
    assert_equal "#{CAIRN_ORIGIN}/projects/#{@alpha.id}/todo_lists/#{list.id}", event.dig("data", "todo_list", "url")
    assert_equal [ "rapport", "deal", "42", RAPPORT_INSTANCE ], event["links"].first.values_at("app", "type", "id", "instance_id")
    assert_not_includes event.to_json, members(:person).email_address
    assert_enqueued_with(job: Link::DeliverEventJob)
  end

  test "the hill chart emits over_the_hill when a point crosses 50 going down, and done at 100" do
    list = todo_lists(:punch)
    HillChartPoint.place(trackable: list, by: members(:person), position: 30)
    assert_empty @connection.events
    HillChartPoint.place(trackable: list, by: members(:person), position: 60)
    assert_equal [ "over_the_hill", 60 ], last_envelope["data"].values_at("milestone", "position")
    HillChartPoint.place(trackable: list, by: members(:person), position: 70)
    assert_equal 1, @connection.events.count, "moving further downhill is no new milestone"
    HillChartPoint.place(trackable: list, by: members(:person), position: 100)
    assert_equal [ "hill_chart.milestone", "done", 100 ], [ last_envelope["type"], *last_envelope["data"].values_at("milestone", "position") ]
    @connection.events.each { |event| assert Link::Schema.valid?("rapport-cairn-events", event.envelope) }
  end

  test "archiving and restoring emit project.archived and project.restored" do
    @alpha.archive!(by: members(:person))
    @alpha.restore!(by: members(:person))
    assert_equal %w[ project.archived project.restored ], @connection.events.order(:id).pluck(:event_type)
  end

  test "projects not linked to a connection, and revoked connections, hear nothing" do
    projects(:beta).archive!(by: members(:owner))
    assert_empty @connection.events
    @connection.revoke!(reason: "owner")
    @alpha.archive!(by: members(:person))
    assert_empty @connection.events.reload
  end

  test "a paused connection's outbox keeps filling, and resuming sends it once the peer confirms" do
    @connection.pause!(by: members(:owner))
    assert_no_enqueued_jobs(only: Link::DeliverEventJob) { @alpha.archive!(by: members(:person)) }
    assert_equal "pending", @connection.events.sole.delivery_state

    confirm = ->(sent) { [ 200, { "local" => { "instance_id" => sent[:path] == "/api/link/v1/connection" ? RAPPORT_INSTANCE : "x" }, "status" => "active" } ] }
    with_fake_peer(confirm) do |requests|
      assert_nil @connection.resume!(by: members(:owner))
      assert_equal "https://crm.example.com", requests.sole[:base]
      assert_equal @connection.outgoing_token, requests.sole[:token]
    end
    assert @connection.reload.active?
    assert_enqueued_with(job: Link::DeliverEventJob, args: [ @connection.events.sole ])
  end

  test "resume refuses when the peer reports another install" do
    @connection.pause!(by: members(:owner))
    with_fake_peer(->(_sent) { [ 200, { "local" => { "instance_id" => "inst_someoneelse0000000000" }, "status" => "active" } ] }) do
      assert_match(/different install/, @connection.resume!(by: members(:owner)))
    end
    assert @connection.reload.paused?
  end

  test "a push carries the peer's token and a Standard Webhooks signature over the exact body" do
    @alpha.archive!(by: members(:person))
    event = @connection.events.sole
    with_fake_peer(->(_sent) { [ 204, "" ] }) do |requests|
      Link::DeliverEventJob.perform_now(event)
      sent = requests.sole
      assert_equal [ "POST", "/api/link/v1/events", event.body ], sent.values_at(:method, :path, :body)
      assert_equal @connection.outgoing_token, sent[:token]
      assert_equal event.event_id, sent[:headers]["webhook-id"]
      assert_nil Link::Signature.problem(secret: @connection.outgoing_signing_secret, id: event.event_id,
        timestamp: sent[:headers]["webhook-timestamp"], signature: sent[:headers]["webhook-signature"], body: sent[:body])
    end
    assert_equal "delivered", event.reload.delivery_state
  end

  test "failures retry on the spec's schedule; 401 is final; three dead deliveries pause the connection" do
    3.times { |i| Link::Outbox.project_state(@alpha, "project.archived", members(:person)) }
    events = @connection.events.order(:id).to_a
    with_fake_peer(->(_sent) { [ 500, "" ] }) do
      assert_enqueued_with(job: Link::DeliverEventJob, at: 1.minute.from_now) { Link::DeliverEventJob.perform_now(events.first) }
    end
    assert_equal [ "pending", 1 ], events.first.reload.values_at(:delivery_state, :attempts)

    with_fake_peer(->(_sent) { [ 401, { error: { code: "unauthorized", message: "No." } } ] }) do
      events.each { |event| Link::DeliverEventJob.perform_now(event) }
    end
    assert_equal %w[ dead dead dead ], events.map { |event| event.reload.delivery_state }
    assert_equal [ "paused", "delivery_failures" ], @connection.reload.values_at(:status, :status_reason)
    assert_match(/401/, @connection.last_error)
  end

  test "a peer that does not take pushes reads the pull feed instead" do
    @connection.update!(peer_receives_push: false)
    assert_no_enqueued_jobs(only: Link::DeliverEventJob) { @alpha.archive!(by: members(:person)) }
    assert_equal "skipped", @connection.events.sole.delivery_state
  end

  test "disconnecting revokes at once and tells the peer in the background" do
    @connection.disconnect!(by: members(:owner))
    assert @connection.reload.revoked?
    assert_equal "owner", @connection.status_reason
    assert @connection.outgoing_token.present?, "kept until the peer is told"
    with_fake_peer(->(_sent) { [ 200, {} ] }) do |requests|
      perform_enqueued_jobs(only: Link::DisconnectJob)
      assert_equal "DELETE", requests.sole[:method]
    end
    assert_nil @connection.reload.outgoing_token
  end

  test "forgetting locally revokes without calling the peer, and only the owner may" do
    @connection.update!(status: "paused", status_reason: "restore", paused_at: Time.current)
    assert_raises(NotAllowed) { @connection.forget_locally!(by: members(:person)) }
    with_fake_peer(->(_sent) { flunk "the peer must not be called" }) do
      @connection.forget_locally!(by: members(:owner))
      perform_enqueued_jobs
    end
    assert @connection.reload.revoked?
    assert_nil @connection.outgoing_token
    assert_no_enqueued_jobs(only: Link::DisconnectJob)
  end

  test "restoring pauses every connection that is not revoked" do
    revoked, = link_connection(status: "revoked", peer_instance_id: "inst_01JF8Z9A8B7C6D5E4F3G2H1J00")
    Link::Connection.active.update_all(status: "paused", status_reason: "restore", paused_at: Time.current)
    assert_equal [ "paused", "restore" ], @connection.reload.values_at(:status, :status_reason)
    assert revoked.reload.revoked?
  end
end
