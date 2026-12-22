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
    has_many :access_tokens, dependent: :destroy
    has_many :agent_tokens, foreign_key: :member_id, inverse_of: :agent

    validates :owned_by, presence: true, if: :agent?
    validate :agent_shape, if: :agent?
    # has_secure_password asks every member for a password; an agent has none.
    validate { errors.delete(:password, :blank) if agent? }

    # A person who leaves takes their agents with them.
    after_update :revoke_agents, if: -> { person? && saved_change_to_removed_at? && removed_at.present? }
    after_update -> { access_tokens.active.update_all(revoked_at: Time.current) }, if: -> { saved_change_to_removed_at? && removed_at.present? }
  end

  class_methods do
    # Adds an agent for owner and issues its first token. Optionally adds the
    # agent to any of project_ids that by is on as a team member. Returns the
    # agent and the token, which is shown this once and never stored.
    def add_agent!(owner:, name:, by:, read_only: false, create_project: false, project_ids: [])
      raise NotAllowed, "only its owner or the owner of Cairn adds an agent" unless by.active? && !by.read_only? && (by == owner || by.owner?)
      raise NotAllowed, "an agent belongs to an active person" unless owner.person? && owner.active?
      raise NotAllowed, "a client account has no agents" if Access.new(owner).client_only?

      transaction do
        agent = create!(kind: "agent", name: name, owned_by: owner, create_project: create_project)
        token = AgentToken.issue!(agent, read_only: read_only)
        ids = Array(project_ids).compact_blank
        if ids.any?
          Access.new(by).team_projects.active.where(id: ids).find_each do |project|
            project.add_member!(agent, by: by)
          end
        end
        [ agent, token ]
      end
    end
  end

  # Set for the length of one request when the agent acts through a read-only
  # token; Access then refuses every change.
  attr_writer :read_only

  def read_only?
    @read_only == true
  end

  # The token this member acts through for the length of one request; nil when
  # they are signed in on the web. It limits what Access allows them.
  attr_reader :access_token

  def act_through(token)
    @access_token = token
    @read_only = token.reading_only?
    @starts_agents = token.allows?("start_agents")
  end

  # May this member start agents at all in this request? Not through a
  # personal access token without that scope (Access#start? asks).
  def starts_agents?
    @starts_agents != false
  end

  # Acts with no power to start agents, whatever Access would say.
  def without_starting_agents
    tap { @starts_agents = false }
  end

  # The name with whose agent it is, wherever a member is shown.
  def display_name
    agent? && owned_by ? "#{name} (#{owned_by.name}'s agent)" : name
  end

  # May this member manage the agent: revoke it, add it to projects?
  def manages_agent?(agent)
    agent.agent? && active? && person? && !read_only? && (owner? || agent.owned_by_id == id)
  end

  # Stops the agent for good: it is removed and its tokens no longer work.
  def revoke!(by:)
    raise NotAllowed, "only its owner or the owner of Cairn revokes an agent" unless by.manages_agent?(self)

    stop_agent
  end

  # Rotates the agent's active bearer token in place without deleting the agent
  # or losing its project memberships or history. Returns the new token once.
  def rotate_token!(by:, read_only: nil)
    raise NotAllowed, "only its owner or the owner of Cairn rotates an agent's token" unless by.manages_agent?(self)
    raise NotAllowed, "a revoked agent cannot rotate its token" unless active?

    transaction do
      preserve_read_only = read_only.nil? ? agent_tokens.active.any?(&:read_only?) : read_only
      agent_tokens.active.update_all(revoked_at: Time.current)
      AgentToken.issue!(self, read_only: preserve_read_only)
    end
  end

  # Renames the agent, or makes its token read-only or not, in place: the
  # token it has keeps working. Its tokens carry its name, so they follow.
  def change_agent!(by:, name: nil, read_only: nil)
    raise NotAllowed, "only its owner or the owner of Cairn changes an agent" unless by.manages_agent?(self)
    raise NotAllowed, "a revoked agent cannot be changed" unless active?

    transaction do
      unless name.nil?
        update!(name: name)
        agent_tokens.active.update_all(name: self.name)
      end
      agent_tokens.active.update_all(read_only: read_only) unless read_only.nil?
    end
  end

  # Is the token it acts through read-only?
  def read_only_token?
    agent_tokens.active.any?(&:read_only?)
  end

  # Does this agent ask for its own work (next_work) rather than wait for a
  # connector? work_asked_at is when it last asked.
  def pulls_work?
    agent? && work_asked_at.present?
  end

  # Lets the agent start projects of its own, or stops it (off until then).
  # Its owner is put on every project it starts (Project.start).
  def allow_projects!(allowed, by:)
    raise NotAllowed, "only its owner or the owner of Cairn decides that" unless by.manages_agent?(self)

    update!(create_project: allowed)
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
