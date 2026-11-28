# Work whose access was lost is cancelled, with the reason: the agent was
# revoked or taken off the project, whoever asked was removed or may no
# longer start the agent or see the item, or the item, its to-do list or its
# project was archived. The models that change those things recheck their
# requests at that moment (AgentWork, Member::Work, Project::AgentWork,
# TodoList::AgentWork); handing out and every connector report recheck too,
# so a change no callback saw still cannot send text or keep a session going.
module WorkRequest::Rechecking
  extend ActiveSupport::Concern

  class_methods do
    def recheck_all
      unfinished.find_each(&:recheck!)
    end
  end

  # Why the work may not go on, or nil when it may.
  def lost_access_reason
    return "its agent was revoked" unless agent.active?
    return "whoever asked was removed" unless requested_by.active?
    return "whoever asked may no longer start its agent" unless Access.new(requested_by).start?(agent)
    return "its item was deleted" if item.nil?
    return "whoever asked can no longer see its item" unless Access.new(requested_by).see?(item)

    item.agent_work_blocker(agent)
  end

  # Cancels it, with why, if it is unfinished and access was lost. True
  # when the work may go on.
  def recheck!
    return true unless unfinished?

    reason = lost_access_reason
    return true unless reason

    with_lock do
      update!(status: "cancelled", reason: reason, ended_at: Time.current) if unfinished?
    end
    false
  end
end
