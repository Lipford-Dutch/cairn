require "test_helper"

class AgentCommandCenterTest < ActiveSupport::TestCase
  setup do
    @pat = members(:person)
    @sam = members(:teammate)
    @other = members(:other)
    @agent = members(:pats_agent)
    @project = projects(:alpha)
    @project.memberships.find_or_create_by!(member: @agent)
    @board = boards(:alpha_board)
    @todo_col = columns(:alpha_todo)
    @doing_col = columns(:alpha_doing)
    @card = cards(:frame_walls)
  end

  test "WorkRequestLog validates kind, caps message at 500 chars and retains at most 100 logs" do
    request = start_work_request
    long = "a" * 650
    log = request.log_progress!(message: long, claim: request.claim, kind: "step")
    assert_equal 500, log.message.length
    assert_equal "step", log.kind

    invalid = WorkRequestLog.new(work_request: request, kind: "bogus", message: "hi")
    assert_not invalid.valid?

    105.times { |i| request.log_progress!(message: "Entry #{i}", claim: request.claim, kind: "tool") }
    assert_equal 100, request.logs.count
    assert_equal "Entry 104", request.logs.last.message
  end

  test "ConnectorToken presence tracks last_seen_at, machine_name, and Member#connector_online?" do
    token, = ConnectorToken.issue!(@pat, name: "Workstation", by: @pat)
    assert_not token.online?
    assert_not @agent.connector_online?

    token.record_presence!(machine_name: "omarchy")
    assert token.reload.online?
    assert_equal "omarchy", token.machine_name
    assert @agent.connector_online?
    assert_equal token, @agent.online_connector

    travel 3.minutes do
      assert_not token.online?
      assert_not @agent.connector_online?
    end

    token.revoke!(by: @pat)
    assert_not token.online?
    assert_not @agent.connector_online?
  end

  test "ColumnAutomation validates active project agent and start permission" do
    off_project_agent = Member.add_agent!(owner: @pat, name: "Outside Agent", by: @pat).first
    automation = ColumnAutomation.new(column: @doing_col, auto_assign_agent: off_project_agent, configured_by: @pat)
    assert_not automation.valid?
    assert_includes automation.errors[:auto_assign_agent], "must be on this project"

    unstartable = ColumnAutomation.new(column: @doing_col, auto_assign_agent: @agent, configured_by: @sam)
    assert_not unstartable.valid?
    assert_includes unstartable.errors[:auto_assign_agent], "cannot be started by you"

    valid = ColumnAutomation.configure!(column: @doing_col, by: @pat, auto_assign_agent_id: @agent.id, auto_enable_vote: true)
    assert valid.persisted?
    assert_equal @agent, valid.auto_assign_agent
    assert valid.auto_enable_vote?
  end

  test "moving a card into an automated column assigns agent, queues work, and opens vote" do
    ColumnAutomation.configure!(column: @doing_col, by: @pat, auto_assign_agent_id: @agent.id, auto_enable_vote: true)

    assert_difference -> { WorkRequest.count }, 1 do
      assert_difference -> { Vote.count }, 1 do
        @card.move_to(@doing_col, position: 0, by: @pat)
      end
    end

    assert_includes @card.reload.assignees, @agent
    assert_equal @agent, @card.work_requests.last.agent
    assert @card.vote.present?

    # Moving within the same column does not duplicate work or vote
    assert_no_difference -> { WorkRequest.count } do
      @card.move_to(@doing_col, position: 0, by: @pat)
    end
  end

  test "column automation does not assign agent when mover cannot start the agent" do
    ColumnAutomation.configure!(column: @doing_col, by: @pat, auto_assign_agent_id: @agent.id, auto_enable_vote: true)

    assert_no_difference -> { WorkRequest.count } do
      assert_difference -> { Vote.count }, 1 do
        @card.move_to(@doing_col, position: 0, by: @sam)
      end
    end
    assert_not_includes @card.reload.assignees, @agent
  end

  test "completing a step hands off to the next unticked step's agent" do
    agent_b = Member.add_agent!(owner: @pat, name: "Reviewer Bot", by: @pat).first
    @project.memberships.create!(member: agent_b)

    step1 = @card.add_step(by: @pat, title: "Write patch", assignee_id: @agent.id)
    step2 = @card.add_step(by: @pat, title: "Review patch", assignee_id: agent_b.id)

    # Human completes step1 -> queues work for agent_b mentioning step2 title
    assert_difference -> { WorkRequest.where(agent: agent_b).count }, 1 do
      step1.complete!(by: @pat)
    end
    request = WorkRequest.where(agent: agent_b).last
    assert_includes @card.reload.assignees, agent_b
    assert_includes request.description, "Review patch"
    assert_equal @pat, request.requested_by

    # Agent A, at work on the card, completes a step -> hands off to agent_c for Pat, who gave it the step
    start_work_request
    agent_c = Member.add_agent!(owner: @pat, name: "Deploy Bot", by: @pat).first
    @project.memberships.create!(member: agent_c)
    step3 = @card.add_step(by: @pat, title: "Deploy release", assignee_id: agent_c.id)

    assert_difference -> { WorkRequest.where(agent: agent_c).count }, 1 do
      step2.complete!(by: @agent)
    end
    handoff = WorkRequest.where(agent: agent_c).last
    assert_equal @pat, handoff.requested_by
    assert_includes handoff.description, "Deploy release"
    assert_not step3.completed?
  end

  test "Overview lists active work requests and filters rows" do
    @project.pin!(by: @pat)
    WorkRequest.ask(agent: @agent, item: @card, by: @pat)

    overview = Overview.new(@pat)
    assert_equal 1, overview.active_work_requests.size
    assert_equal [ @project ], overview.rows(filter: "pinned").map(&:project)
    assert_equal [ @project ], overview.rows(filter: "active_agents").map(&:project)
    assert_empty overview.rows(filter: "on_hold")
  end

  private
    def start_work_request
      request = WorkRequest.ask(agent: @agent, item: @card, by: @pat)
      handed = WorkRequest.hand_out([ @agent.id ])
      handed.start!(claim: handed.claim)
      handed.reload
    end
end
