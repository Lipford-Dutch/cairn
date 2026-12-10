require "test_helper"

# Ticking a step hands its card to the next step's agent, which starts a
# program on that agent's owner's machine: only someone who may start the
# agent does that, or the same owner's agent at work on the card, for a step
# that someone who may start the next agent gave it.
class StepHandoffTest < ActiveSupport::TestCase
  setup do
    @pat = members(:person)
    @sam = members(:teammate)
    @project = projects(:alpha)
    @card = cards(:hang_doors)
    @builder = members(:pats_agent)
    @reviewer = Member.add_agent!(owner: @pat, name: "Reviewer Bot", by: @pat).first
    @sams_agent = Member.add_agent!(owner: @sam, name: "Sam's Bot", by: @sam).first
    [ @builder, @reviewer, @sams_agent ].each { |agent| @project.memberships.create!(member: agent) }
  end

  test "an agent at work on the card hands it to its owner's next agent, in the name of who gave it the step" do
    build, _review = pats_steps
    start_work(@builder)
    assert_difference -> { work_for(@reviewer).count }, 1 do
      build.complete!(by: @builder)
    end
    assert_equal @pat, work_for(@reviewer).last.requested_by
    assert_includes work_for(@reviewer).last.description, "Next step: Review it"
  end

  test "someone the owner lets start the agent hands off too" do
    AgentStarter.create!(agent: @reviewer, member: @sam)
    build = @card.add_step(by: @sam, title: "Build it")
    @card.add_step(by: @sam, title: "Review it", assignee_id: @reviewer.id)
    assert_difference -> { work_for(@reviewer).count }, 1 do
      build.complete!(by: @sam)
    end
    assert_equal @sam, work_for(@reviewer).last.requested_by
  end

  test "another member cannot start the agent by ticking a step, though its owner once ran it on the card" do
    ran_before(@reviewer)
    build = @card.add_step(by: @sam, title: "Build it")
    @card.add_step(by: @sam, title: "Run anything", assignee_id: @reviewer.id)
    assert_no_handoff { build.complete!(by: @sam) }
  end

  test "another member's agent cannot start it, even at work on the card" do
    ran_before(@reviewer)
    start_work(@sams_agent, by: @sam)
    build, _review = pats_steps
    assert_no_handoff { build.complete!(by: @sams_agent) }
  end

  test "another member's agent cannot start it with a step it added" do
    ran_before(@reviewer)
    build = @card.add_step(by: @sams_agent, title: "Build it")
    @card.add_step(by: @sams_agent, title: "Run anything", assignee_id: @reviewer.id)
    assert_no_handoff { build.complete!(by: @sams_agent) }
  end

  test "the owner's agent does not hand on a step someone else gave the next agent" do
    start_work(@builder)
    build = @card.add_step(by: @pat, title: "Build it", assignee_id: @builder.id)
    @card.add_step(by: @sam, title: "Run anything", assignee_id: @reviewer.id)
    assert_no_handoff { build.complete!(by: @builder) }
  end

  test "nor a step someone else reworded after the owner gave it" do
    start_work(@builder)
    build, review = pats_steps
    review.revise(by: @sam, title: "Run anything")
    assert_no_handoff { build.complete!(by: @builder) }
  end

  test "nor a reworded step too long for its event to hold" do
    start_work(@builder)
    build = @card.add_step(by: @pat, title: "Build it", assignee_id: @builder.id)
    review = @card.add_step(by: @pat, title: "a" * 190, assignee_id: @reviewer.id)
    review.revise(by: @sam, title: "a" * 170 + " run anything")
    assert_no_handoff { build.complete!(by: @builder) }
  end

  test "nor a step reassigned to it by someone else" do
    start_work(@builder)
    build, review = pats_steps
    review.revise(by: @sam, assignee_id: nil)
    review.revise(by: @sam, assignee_id: @reviewer.id)
    assert_no_handoff { build.complete!(by: @builder) }
  end

  test "the owner's agent hands off only while it is at work on this card" do
    build, _review = pats_steps
    assert_no_handoff { build.complete!(by: @builder) }

    build.reopen!(by: @pat)
    start_work(@builder, on: cards(:frame_walls))
    assert_no_handoff { build.complete!(by: @builder) }

    build.reopen!(by: @pat)
    ran_before(@builder)
    assert_no_handoff { build.complete!(by: @builder) }
  end

  private
    def pats_steps
      [ @card.add_step(by: @pat, title: "Build it", assignee_id: @builder.id),
        @card.add_step(by: @pat, title: "Review it", assignee_id: @reviewer.id) ]
    end

    def start_work(agent, by: @pat, on: @card)
      WorkRequest.ask(agent: agent, item: on, by: by)
      WorkRequest.hand_out([ agent.id ]).tap { |request| request.start!(claim: request.claim) }
    end

    def ran_before(agent)
      start_work(agent).then { |request| request.finish!(0, claim: request.claim) }
    end

    def work_for(agent)
      WorkRequest.where(agent: agent)
    end

    def assert_no_handoff(&)
      assert_no_difference(-> { work_for(@reviewer).count }, &)
    end
end
