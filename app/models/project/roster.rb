# Choosing who is on a project. Only active members can be added, and only by
# someone who may change the project.
module Project::Roster
  extend ActiveSupport::Concern

  included do
    has_many :memberships, dependent: :destroy
    has_many :members, through: :memberships
  end

  # Active members not on the project yet that this member may add, for the
  # add form: every person, and only the agents they manage.
  def addable_members(by:)
    Member.active.where.not(id: memberships.select(:member_id)).by_name.includes(:owned_by)
      .select { |member| member.person? || by.manages_agent?(member) }
  end

  # Who can be @mentioned in the project's formatted text.
  def mentionable_members
    members.active.by_name
  end

  # role is "member" (the team) or "client"; only a person can be a client.
  def add_member!(member, by:, role: "member")
    Access.new(by).change!(self)
    raise NotAllowed, "a removed member cannot be added" unless member.active?
    raise NotAllowed, "only its owner adds an agent to a project" if member.agent? && !by.manages_agent?(member)
    raise NotAllowed, "only a person can be a client" if role.to_s == "client" && !member.person?
    raise NotAllowed, "the owner of Cairn sees everything and cannot be a client" if role.to_s == "client" && member.owner?

    memberships.find_or_create_by!(member: member) { |membership| membership.role = role.presence || "member" }
  end

  # Makes someone on the project a client or a team member again. A person
  # made a client takes their agents off the project with them, as on leaving.
  def change_role!(membership, role:, by:)
    Access.new(by).change!(self)
    raise ArgumentError, "unknown role" unless Membership::ROLES.include?(role.to_s)
    raise NotAllowed, "only a person can be a client" if role.to_s == "client" && !membership.member.person?
    raise NotAllowed, "the owner of Cairn sees everything and cannot be a client" if role.to_s == "client" && membership.member.owner?

    transaction do
      membership.update!(role: role)
      memberships.where(member: membership.member.agents).destroy_all if membership.client?
    end
    membership
  end

  # Takes member off the project, and with a person their agents: an agent is
  # on a project only while its owner is.
  def remove_member!(member, by:)
    Access.new(by).change!(self)
    transaction do
      memberships.where(member: member).or(memberships.where(member: member.agents)).destroy_all
    end
  end
end
