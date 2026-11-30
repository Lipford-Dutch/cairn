# Agents as members. An agent is a member of kind "agent" that belongs to the
# person who added it (owned_by). It has a name but no email or password, and
# acts only through a token (AgentToken). Its owner, or the install's owner,
# revokes it and adds it to projects; it sees only the projects it is on.
# What it does is attributed to it, never to its owner, because it is passed
# as by: like any member.
module Member::Agency
  extend ActiveSupport::Concern

  included do
    belongs_to :owned_by, class_name: "Member", optional: true
    has_many :agents, -> { agent }, class_name: "Member", foreign_key: :owned_by_id, inverse_of: :owned_by
    has_many :agent_tokens, foreign_key: :agent_id, dependent: :destroy, inverse_of: :agent

    validates :owned_by, presence: true, if: :agent?
    validate :agent_shape, if: :agent?
    # has_secure_password asks every member for a password; an agent has none.
    validate { errors.delete(:password, :blank) if agent? }

    # A person who leaves takes their agents with them.
    after_update :revoke_agents, if: -> { person? && saved_change_to_removed_at? && removed_at.present? }
  end

  class_methods do
    # Adds an agent for owner and issues its first token. Returns the agent and
    # the token, which is shown this once and never stored.
    def add_agent!(owner:, name:, by:, read_only: false)
      raise NotAllowed, "only its owner or the owner of Cairn adds an agent" unless by.active? && (by == owner || by.owner?)
      raise NotAllowed, "an agent belongs to an active person" unless owner.person? && owner.active?

      transaction do
        agent = create!(kind: "agent", name: name, owned_by: owner)
        [ agent, AgentToken.issue!(agent, read_only: read_only) ]
      end
    end
  end

  # Set for the length of one request when the agent acts through a read-only
  # token; Access then refuses every change.
  attr_writer :read_only

  def read_only?
    @read_only == true
  end

  # The name with whose agent it is, wherever a member is shown.
  def display_name
    agent? && owned_by ? "#{name} (#{owned_by.name}'s agent)" : name
  end

  # May this member manage the agent: revoke it, add it to projects?
  def manages_agent?(agent)
    agent.agent? && active? && person? && (owner? || agent.owned_by_id == id)
  end

  # Stops the agent for good: it is removed and its tokens no longer work.
  def revoke!(by:)
    raise NotAllowed, "only its owner or the owner of Cairn revokes an agent" unless by.manages_agent?(self)

    stop_agent
  end

  private
    def agent_shape
      errors.add(:owned_by, "must be a person") if owned_by && !owned_by.person?
      errors.add(:owner, "cannot be an agent") if owner?
      errors.add(:email_address, "is not used for an agent") if email_address.present?
      errors.add(:password, "is not used for an agent") if password_digest.present?
    end

    def stop_agent
      transaction do
        update!(removed_at: Time.current) if active?
        agent_tokens.active.update_all(revoked_at: Time.current)
      end
    end

    def revoke_agents
      agents.each { |agent| agent.send(:stop_agent) }
    end
end
