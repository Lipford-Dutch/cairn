require "test_helper"

# Work whose access is lost stops at once, and is never handed out after:
# the card, its to-do list or its project archived; the agent or whoever
# asked taken off the project, removed, or no longer allowed. Also what is
# sent of a description with files in it, starting an agent from the item,
# and the requests an item shows.
class WorkRequestAccessTest < ActiveSupport::TestCase
  setup do
    @pat, @sam, @agent = members(:person), members(:teammate), members(:pats_agent)
    @project, @card, @todo = projects(:alpha), cards(:frame_walls), todos(:nails)
  end

  test "archiving the card cancels its queued and started requests" do
    queued = assign_agent(@card)
    @card.archive!(by: @pat)
    assert_cancelled queued, "its card was archived"

    restored = cards(:hang_doors)
    started = take_and_start(assign_agent(restored))
    restored.archive!(by: @pat)
    assert_cancelled started, "its card was archived"
  end

  test "archiving the to-do list cancels its to-dos' requests" do
    request = take_and_start(assign_agent(@todo))
    @todo.todo_list.archive!(by: @pat)
    assert_cancelled request, "its to-do list was archived"
  end

  test "archiving the project cancels every request in it" do
    todo_request = take_and_start(assign_agent(@todo))
    card_request = assign_agent(@card)
    @project.archive!(by: @pat)
    assert_cancelled card_request, "its project was archived"
    assert_cancelled todo_request, "its project was archived"
  end

  test "taking the agent off the project cancels its work there" do
    request = take_and_start(assign_agent(@card))
    @project.remove_member!(@agent, by: @pat)
    assert_cancelled request, "its agent is no longer on the project"
  end

  test "taking a person off the project takes their agents off and cancels the agents' work there" do
    @agent.allow_to_start!(@sam, by: @pat)
    request = take_and_start(assign_agent(@card, by: @sam))
    elsewhere = projects(:beta)
    elsewhere.memberships.create!(member: @pat)
    elsewhere.memberships.create!(member: @agent)

    @project.remove_member!(@pat, by: @sam)
    assert_not Membership.exists?(project: @project, member: @agent), "the agent left with its owner"
    assert_not Access.new(@agent).see?(@project)
    assert_cancelled request, "its agent is no longer on the project"
    assert Membership.exists?(project: elsewhere, member: @agent), "only from that project"
  end

  test "a requester taken off the project, or removed from Cairn, has their work cancelled" do
    @agent.allow_to_start!(@sam, by: @pat)
    off_project = assign_agent(@card, by: @sam)
    @project.remove_member!(@sam, by: @pat)
    assert_cancelled off_project, "whoever asked can no longer see its item"

    quinn = members(:other)
    @agent.allow_to_start!(quinn, by: @pat)
    @project.memberships.create!(member: quinn)
    removed = assign_agent(@todo, by: quinn)
    quinn.remove!(by: members(:owner))
    assert_cancelled removed, "whoever asked was removed"
  end

  test "taking someone off the allow-list cancels the work they asked for" do
    @agent.allow_to_start!(@sam, by: @pat)
    request = assign_agent(@card, by: @sam)
    @agent.disallow_to_start!(@sam, by: @pat)
    assert_cancelled request, "whoever asked may no longer start its agent"
  end

  test "a change no callback saw is caught when handing out: the request is cancelled, not sent" do
    request = assign_agent(@card)
    Card.where(id: @card.id).update_all(archived_at: Time.current) # behind the models' back
    assert_nil WorkRequest.hand_out([ @agent.id ])
    assert_cancelled request, "its card was archived"

    other = assign_agent(cards(:hang_doors))
    Membership.where(project: @project, member: @agent).delete_all
    assert_nil WorkRequest.hand_out([ @agent.id ])
    assert_cancelled other, "its agent is no longer on the project"
  end

  test "an unfinished request is rechecked on every report" do
    request = take_and_start(assign_agent(@card))
    Project.where(id: @project.id).update_all(archived_at: Time.current)
    api = Cairn::Work::ConnectorApi.new(ConnectorToken.issue!(@pat, name: "Laptop", by: @pat).first, base_url: "http://cairn.test")
    assert_equal "cancelled", api.show(request.id)[:status]
    assert_raises(WorkRequest::Conflict) { api.finished(request.id, request.claim, 0) }
  end

  test "nothing of a file in the description reaches the text sent, whatever its name" do
    name = %q[$(touch /tmp/pwned); rm -rf ~ `id` 'x' "y" | & ; > out.txt]
    bytes = file_fixture("photo.png").binread
    blob = Upload.start(by: @pat, filename: name, byte_size: bytes.bytesize,
      checksum: OpenSSL::Digest::MD5.base64digest(bytes), content_type: "image/png")
    blob.upload_without_unfurling(StringIO.new(bytes))
    assert @card.revise(by: @pat, description: "<p>Before the file</p>#{embed(blob)}<p>After the file, with #{mention(@sam)}</p>")
    assert_includes @card.description.to_plain_text, "touch", "Action Text's own plain text names the file"

    request = assign_agent(@card)
    assert_equal "Before the file\n\nAfter the file, with @Sam Teammate", request.description
    %w[ touch pwned rm id out.txt [ ] ].each { |bit| assert_not_includes request.text("http://cairn.test"), bit }
  end

  test "someone who may start the agent starts it on an item where an assignment started nothing" do
    assign_agent(@card, by: @sam)
    assert_equal [ [ @agent, [] ] ], @card.agent_work
    assert_raises(NotAllowed) { @card.start_agent!(@agent, by: @sam) }

    request = @card.start_agent!(@agent, by: @pat)
    assert_equal [ @pat, "queued" ], [ request.requested_by, request.status ]
    assert_raises(WorkRequest::Conflict) { @card.start_agent!(@agent, by: @pat) }
    assert_raises(NotAllowed) { cards(:hang_doors).start_agent!(@agent, by: @pat) } # not assigned there
  end

  test "an item shows an agent's unfinished request, and the latest finished one" do
    first = take_and_start(assign_agent(@card))
    assert_equal [ first ], @card.agent_work.sole.last
    first.finish!(0, claim: first.claim)
    assert_equal [ first ], @card.agent_work.sole.last, "the latest, though finished"

    second = WorkRequest.ask(agent: @agent, item: @card, by: @pat)
    assert_equal [ second ], @card.agent_work.sole.last
  end

  private
    def assert_cancelled(request, reason)
      request.reload
      assert_equal [ "cancelled", reason ], [ request.status, request.reason ]
      assert_nil WorkRequest.hand_out([ request.agent_id ]) if WorkRequest.queued.where(agent_id: request.agent_id).none?
    end

    def take_and_start(request)
      assert_equal request, WorkRequest.hand_out([ request.agent_id ])
      request.reload.start!(claim: request.claim)
      request
    end
end
