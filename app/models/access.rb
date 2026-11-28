# The one access check. Every web controller, and later the HTTP API and the MCP
# endpoint, asks it on behalf of the member acting, whether a person or an agent:
#
#   access = Access.new(member)
#   access.see?(record)      # may they read it?
#   access.change?(record)   # may they edit it? Always false in an archived project
#   access.see!(record)      # the same two, raising NotAllowed instead of false
#   access.change!(record)
#   access.projects          # every project they can see, as a scope to find in
#
# A record is a Project or anything that answers #project (a board, a card, a
# to-do). The rules: a removed member, or no member, has no access. The
# install's owner sees and changes every project. Anyone else sees a project
# only through a membership on it, and changes it when their role allows and the
# project is not archived. Build a new Access per request or action; it caches
# roles and does not see membership changes made after it looked.
class Access
  def initialize(member)
    @member = member
    @roles = {}
  end

  def projects
    return Project.none unless active?
    return Project.all if @member.owner?

    Project.where(id: Membership.where(member: @member).select(:project_id))
  end

  def see?(record)
    project = project_of(record)
    return false unless active? && project&.persisted?

    @member.owner? || role_on(project).present?
  end

  def change?(record)
    project = project_of(record)
    see?(project) && !project.archived? && writer?(project)
  end

  def see!(record)
    see?(record) or raise NotAllowed, "you cannot see that"
  end

  def change!(record)
    change?(record) or raise NotAllowed, "you cannot change that"
  end

  # Anyone active may start a project.
  def create_project?
    active?
  end

  # Archiving and restoring are the only changes to an archived project.
  def restore?(project)
    see?(project) && project.archived? && writer?(project)
  end

  private
    def active?
      @member.present? && @member.active?
    end

    def project_of(record)
      record.is_a?(Project) ? record : record&.project
    end

    def role_on(project)
      @roles.fetch(project.id) do
        @roles[project.id] = Membership.find_by(project: project, member: @member)&.role
      end
    end

    # A client role (later) would see but not write.
    def writer?(project)
      @member.owner? || role_on(project) == "member"
    end
end
