# Choosing who is on a project. Only active members can be added, and only by
# someone who may change the project.
module Project::Roster
  extend ActiveSupport::Concern

  included do
    has_many :memberships, dependent: :destroy
    has_many :members, through: :memberships
  end

  # Active members not on the project yet, for the add form.
  def addable_members
    Member.active.where.not(id: memberships.select(:member_id)).by_name
  end

  # Who can be @mentioned in the project's formatted text.
  def mentionable_members
    members.active.by_name
  end

  def add_member!(member, by:)
    Access.new(by).change!(self)
    raise NotAllowed, "a removed member cannot be added" unless member.active?

    memberships.find_or_create_by!(member: member)
  end

  def remove_member!(member, by:)
    Access.new(by).change!(self)
    memberships.where(member: member).destroy_all
  end
end
