# Choosing who is on a project. Only active members can be added, and only by
# someone who may change the project.
module Project::Roster
  extend ActiveSupport::Concern

  # Refused: a client-only account put on a team by someone other than the
  # install's owner.
  class ClientElsewhere < NotAllowed; end

  included do
    has_many :memberships, dependent: :destroy
    has_many :members, through: :memberships
  end

  def active_team_members
    Member.active.where(id: memberships.team.select(:member_id))
  end

  # Active members not on the project yet that this member may add, for the
  # add form: every person, and only the agents they manage. A client-only
  # account (a client somewhere, on no team) is listed for the install's
  # owner, and for anyone else only when they share a project, so a team
  # member does not learn every client's name.
  def addable_members(by:)
    shared = Membership.where(project_id: Access.new(by).projects.select(:id)).select(:member_id)
    Member.active.where.not(id: memberships.select(:member_id)).by_name.includes(:owned_by).select do |member|
      if member.agent? then by.manages_agent?(member)
      elsif client_only_member?(member) then by.owner? || shared.exists?(member_id: member.id)
      else true
      end
    end
  end

  # Is member a client somewhere and on no project's team? They join a
  # project as a client unless the install's owner says otherwise.
  def client_only_member?(member)
    Access.new(member).client_only?
  end

  # Who can be @mentioned in the project's formatted text. On an item that
  # is not shown to clients (or a new one, or a comment whose item is not
  # known), the team only: a client could not see it and would never be told.
  def mentionable_members(on: nil)
    scope = members.active.by_name
    return scope if on.nil?

    item = on.is_a?(Comment) ? on.commentable : on
    return scope if item && item_shown_to_clients?(item)

    scope.where(id: memberships.team.select(:member_id))
  end

  # role is "member" (the team) or "client"; only a person can be a client.
  def add_member!(member, by:, role: "member")
    Access.new(by).change!(self)
    raise NotAllowed, "a removed member cannot be added" unless member.active?
    raise NotAllowed, "only its owner adds an agent to a project" if member.agent? && !by.manages_agent?(member)
    raise NotAllowed, "only a person can be a client" if role.to_s == "client" && !member.person?
    raise NotAllowed, "the owner of Cairn sees everything and cannot be a client" if role.to_s == "client" && member.owner?
    if role.to_s != "client" && !by.owner? && client_only_member?(member)
      raise ClientElsewhere, "#{member.name} is a client elsewhere; only the owner of Cairn can put them on a team"
    end

    memberships.find_or_create_by!(member: member) { |membership| membership.role = role.presence || "member" }
  end

  # Makes someone on the project a client or a team member again. A person
  # made a client takes their agents off the project with them, as on leaving.
  def change_role!(membership, role:, by:)
    Access.new(by).change!(self)
    raise ArgumentError, "unknown role" unless Membership::ROLES.include?(role.to_s)
    raise NotAllowed, "only a person can be a client" if role.to_s == "client" && !membership.member.person?
    raise NotAllowed, "the owner of Cairn sees everything and cannot be a client" if role.to_s == "client" && membership.member.owner?
    if role.to_s == "member" && membership.client? && !by.owner? && client_only_member?(membership.member)
      raise ClientElsewhere, "#{membership.member.name} is a client elsewhere; only the owner of Cairn can put them on a team"
    end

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

  private
    def item_shown_to_clients?(item)
      case item
      when Step then item.card.visible_to_clients?
      when Todo then item.todo_list&.visible_to_clients?
      else item.respond_to?(:visible_to_clients?) && item.visible_to_clients?
      end
    end
end
