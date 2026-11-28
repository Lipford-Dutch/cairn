# Starting agents working (M9). A person has connector tokens, which take the
# work queued for their agents. An agent has an allow-list: members its owner
# allows, by name, to start it by assigning it. Access#start? reads it.
# A person who leaves loses their connector tokens; an agent that is revoked
# has its unfinished work cancelled.
module Member::Work
  extend ActiveSupport::Concern

  included do
    has_many :connector_tokens, dependent: :destroy
    has_many :agent_starters, foreign_key: :agent_id, dependent: :destroy, inverse_of: :agent
    has_many :starters, through: :agent_starters, source: :member
    has_many :work_requests, foreign_key: :agent_id, inverse_of: :agent

    after_update :end_work, if: -> { saved_change_to_removed_at? && removed_at.present? }
  end

  # Lets member start this agent. Only the agent's owner decides.
  def allow_to_start!(member, by:)
    check_starters_change!(by)
    raise NotAllowed, "its owner starts it already" if member == owned_by

    agent_starters.find_or_create_by!(member: member)
  end

  def disallow_to_start!(member, by:)
    check_starters_change!(by)
    agent_starters.where(member: member).destroy_all
  end

  # Is member its owner or on its allow-list? (Access#start? adds the rest.)
  def startable_by?(member)
    agent? && (owned_by_id == member.id || agent_starters.exists?(member_id: member.id))
  end

  private
    def check_starters_change!(by)
      raise NotAllowed, "only its owner chooses who may start an agent" unless agent? && by.active? && by.id == owned_by_id
    end

    def end_work
      if agent?
        work_requests.unfinished.each { |request| request.fail!("its agent was revoked") }
      else
        connector_tokens.active.update_all(revoked_at: Time.current)
      end
    end
end
