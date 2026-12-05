require "test_helper"

# Assigning an agent queues work when the one assigning may start it, and
# what is held is the item's title, plain description and path; the states
# a request moves through; and the events each change writes.
class WorkRequestTest < ActiveSupport::TestCase
  setup do
    @pat, @sam, @agent = members(:person), members(:teammate), members(:pats_agent)
    @card = cards(:frame_walls)
    @card.revise(by: @pat, description: "<p>Studs at <strong>16 inches</strong>.</p>")
  end

  test "its owner assigning the agent queues a request holding the title, plain description and path" do
    request = assign_agent(@card)

    assert request.queued?
    assert_equal [ @agent, @pat, @card, projects(:alpha) ], [ request.agent, request.requested_by, request.item, request.project ]
    assert_equal "Frame the walls", request.title
    assert_equal "Studs at 16 inches.", request.description
    assert_equal "/projects/#{projects(:alpha).id}/cards/#{@card.id}", request.path
    assert_equal "Frame the walls\n\nStuds at 16 inches.\n\nhttps://cairn.test/projects/#{projects(:alpha).id}/cards/#{@card.id}",
      request.text("https://cairn.test/")
  end

  test "a to-do made with the agent assigned queues a request for its maker" do
    projects(:alpha).memberships.create!(member: @agent)
    todo = todo_lists(:punch).add_todo(by: @pat, title: "Sand the deck", notes: "<p>Grit 80</p>", assignee_ids: [ @agent.id ])

    request = todo.work_requests.sole
    assert_equal [ @pat, "Sand the deck", "Grit 80" ], [ request.requested_by, request.title, request.description ]
  end

  test "a member not its owner and not allowed assigns it as an ordinary assignment that starts nothing" do
    assert_nil assign_agent(@card, by: @sam)
    assert_includes @card.reload.assignees, @agent
    assert_equal [ [ @agent, [] ] ], @card.agent_work
  end

  test "a member its owner allows by name starts it" do
    @agent.allow_to_start!(@sam, by: @pat)
    request = assign_agent(@card, by: @sam)
    assert_equal @sam, request.requested_by
  end

  test "another agent assigning it starts nothing" do
    other = Member.add_agent!(owner: @pat, name: "Helper", by: @pat).first
    projects(:alpha).memberships.create!(member: other)
    assert_nil assign_agent(@card, by: other)
  end

  test "editing an item the agent is already on asks nothing again" do
    assign_agent(@card)
    assert_no_difference -> { WorkRequest.count } do
      @card.revise(by: @pat, title: "Frame the walls again", assignee_ids: @card.assignees.ids)
    end
  end

  test "an agent has one unfinished request per item: a second ask is a conflict, kept by the database" do
    first = assign_agent(@card)
    error = assert_raises(WorkRequest::Conflict) { WorkRequest.ask(agent: @agent, item: @card, by: @pat) }
    assert_equal "Builder Bot is already working on this", error.message
    assert_equal [ first ], @card.work_requests.unfinished.where(agent: @agent).to_a

    first.cancel!(by: @pat)
    assert WorkRequest.ask(agent: @agent, item: @card, by: @pat).queued?, "once it is done, it can be asked again"
  end

  test "the migration cancels doubled unfinished requests, keeping the oldest, then adds the unique index" do
    load Rails.root.join(Dir["db/migrate/*_one_unfinished_work_request_per_agent_and_item.rb"].sole).to_s
    migration = OneUnfinishedWorkRequestPerAgentAndItem.new
    ActiveRecord::Migration.suppress_messages { migration.down }
    first = assign_agent(@card)
    doubles = 2.times.map { WorkRequest.ask(agent: @agent, item: @card, by: @pat) }

    ActiveRecord::Migration.suppress_messages { migration.up }
    assert first.reload.queued?
    assert doubles.map(&:reload).all?(&:cancelled?)
    assert_equal "it was a second request for the same work", doubles.first.reason
    assert_raises(WorkRequest::Conflict) { WorkRequest.ask(agent: @agent, item: @card, by: @pat) }
  end

  test "unassigning the agent cancels its unfinished request; assigning it again asks afresh" do
    request = assign_agent(@card)
    @card.revise(by: @pat, assignee_ids: [])
    assert request.reload.cancelled?
    assert_equal @pat, request.cancelled_by

    again = assign_agent(@card)
    assert_not_equal request, again
    assert_equal [ [ @agent, [ again ] ] ], @card.agent_work
  end

  test "reassigned by someone who may not start it, the item shows no earlier request" do
    assign_agent(@card)
    @card.revise(by: @pat, assignee_ids: [])
    assign_agent(@card, by: @sam)
    assert_equal [ [ @agent, [] ] ], @card.agent_work
  end

  test "handed out once, started, finished with exit status zero" do
    request = assign_agent(@card)
    assert_equal request, WorkRequest.hand_out([ @agent.id ])
    assert_nil WorkRequest.hand_out([ @agent.id ]), "a request is handed out once"

    request.reload.start!(claim: request.claim)
    assert request.started?
    request.finish!(0, claim: request.claim)
    assert request.finished?
    assert_equal 0, request.exit_status
  end

  test "a stale claim is refused: a connector that lost the hand-out cannot start or finish it" do
    request = assign_agent(@card)
    WorkRequest.hand_out([ @agent.id ])
    stale = request.reload.claim
    assert stale.present?
    travel WorkRequest::START_WITHIN + 1.second
    WorkRequest.expire_overdue
    assert_nil request.reload.claim
    assert_raises(WorkRequest::Conflict) { request.start!(claim: stale) }

    WorkRequest.hand_out([ @agent.id ])
    fresh = request.reload.claim
    assert_not_equal stale, fresh
    assert_raises(WorkRequest::Conflict) { request.start!(claim: stale) }
    assert_raises(WorkRequest::Conflict) { request.start!(claim: "") }
    request.start!(claim: fresh)
    assert_raises(WorkRequest::Conflict) { request.finish!(0, claim: stale) }
    request.finish!(0, claim: fresh)
    assert request.finished?
  end

  test "a non-zero exit status is failed" do
    request = assign_agent(@card)
    WorkRequest.hand_out([ @agent.id ])
    request.reload.start!(claim: request.claim)
    request.finish!(3, claim: request.claim)
    assert request.failed?
    assert_equal "ended with exit status 3", request.reason
  end

  test "reports out of order are refused and change nothing" do
    request = assign_agent(@card)
    assert_raises(WorkRequest::Conflict) { request.start!(claim: request.claim) } # not handed out
    assert_raises(WorkRequest::Conflict) { request.finish!(0, claim: request.claim) }
    WorkRequest.hand_out([ @agent.id ])
    request.reload.cancel!(by: @pat)
    assert_raises(WorkRequest::Conflict) { request.start!(claim: request.claim) }
    assert_raises(WorkRequest::Conflict) { request.finish!(0, claim: request.claim) }
    assert request.reload.cancelled?
  end

  test "only whoever asked, or the agent's owner, cancels, while it is unfinished" do
    request = assign_agent(@card)
    assert_raises(NotAllowed) { request.cancel!(by: @sam) }
    assert_raises(NotAllowed) { request.cancel!(by: members(:owner)) }
    request.cancel!(by: @pat)
    assert request.cancelled?
    assert_raises(WorkRequest::Conflict) { request.cancel!(by: @pat) }

    @agent.allow_to_start!(@sam, by: @pat)
    @card.revise(by: @pat, assignee_ids: [])
    asked_by_sam = assign_agent(@card, by: @sam)
    asked_by_sam.cancel!(by: @pat)
    assert_equal @pat, asked_by_sam.reload.cancelled_by, "the agent's owner can always cancel its work"
  end

  test "handed out and never started: back to the queue once, then failed" do
    request = assign_agent(@card)
    WorkRequest.hand_out([ @agent.id ])
    travel WorkRequest::START_WITHIN + 1.second
    WorkRequest.expire_overdue
    assert request.reload.queued?
    assert_not request.handed_out?

    assert_equal request, WorkRequest.hand_out([ @agent.id ])
    travel WorkRequest::START_WITHIN + 1.second
    WorkRequest.expire_overdue
    assert request.reload.failed?
    assert_equal "no connector reported it started", request.reason
  end

  test "started and never finished fails after the longer limit" do
    request = assign_agent(@card)
    WorkRequest.hand_out([ @agent.id ])
    request.reload.start!(claim: request.claim)
    travel WorkRequest::START_WITHIN + 1.minute
    WorkRequest.expire_overdue
    assert request.reload.started?, "a started request is not held to the start limit"

    travel WorkRequest::FINISH_WITHIN
    WorkRequest.expire_overdue
    assert request.reload.failed?
  end

  test "a queued request never handed out does not expire" do
    request = assign_agent(@card)
    travel 1.day
    WorkRequest.expire_overdue
    assert request.reload.queued?
  end

  test "revoking the agent cancels its unfinished work" do
    request = assign_agent(@card)
    @agent.revoke!(by: @pat)
    assert request.reload.cancelled?
    assert_equal "its agent was revoked", request.reason
  end

  test "each change writes an event naming the request; finished and failed name the agent and whoever asked" do
    request = assign_agent(@card)
    WorkRequest.hand_out([ @agent.id ])
    request.reload.start!(claim: request.claim)
    request.finish!(0, claim: request.claim)

    events = Event.where(work_request: request).order(:id)
    assert_equal %w[ work_requested work_started work_finished ], events.map(&:action)
    assert_equal [ @pat, @agent, @agent ], events.map(&:actor)
    assert_equal [ @card ], events.map(&:eventable).uniq
    assert_equal @pat, events.last.work_request.requested_by

    failed = assign_agent(cards(:hang_doors))
    failed.fail!("its agent was revoked")
    assert_equal "work_failed", Event.where(work_request: failed).last.action
  end

  test "deleting the item cancels its unfinished requests and keeps them" do
    request = assign_agent(@card)
    @card.destroy!

    request.reload
    assert request.cancelled?
    assert_equal [ nil, "its item was deleted" ], [ request.item, request.reason ]
    assert_not Event.where(eventable_type: "Card", eventable_id: @card.id).exists?, "no event is left pointing at the deleted card"
  end

  test "waiting for a connector until one of its owner's connectors has checked in lately" do
    request = assign_agent(@card)
    assert request.waiting_for_connector?

    ConnectorToken.authenticate(connector_token_for(@pat))
    assert_not request.waiting_for_connector?

    travel ConnectorToken::CHECKED_IN_WITHIN + 1.second
    assert request.waiting_for_connector?
  end
end
