# The one access check. Every web controller, and later the HTTP API and the MCP
# endpoint, asks it on behalf of the member acting, whether a person or an agent:
#
#   access = Access.new(member)
#   access.see?(record)      # may they read it?
#   access.change?(record)   # may they edit it? Always false in an archived project
#   access.see!(record)      # the same two, raising NotAllowed instead of false
#   access.change!(record)
#   access.projects          # every project they can see, as a scope to find in
#   access.readable(scope)   # narrows messages or notes to those they can see
#   access.see_file?(blob)   # may they fetch this stored file?
#   access.start?(agent)     # may they start this agent working by assigning it?
#
# A record is a Project or anything that answers #project (a board, a card, a
# to-do). The rules: a removed member, or no member, has no access. The
# install's owner sees and changes every project. Anyone else sees a project
# only through a membership on it, and changes it when their role allows and the
# project is not archived. A draft (a record whose #draft? is true) is seen
# and changed by its author alone, the install's owner included. A comment is
# seen by whoever sees what it is on, so a comment on a draft is as private as
# the draft, and changed by its author alone. A stored file is seen by whoever
# sees an item it is on (a file uploaded straight to Docs & Files, a
# ProjectFile, is such an item); before it is on one, by its uploader alone
# for a day.
# An agent is a member like any other, seeing only the projects it is on, and
# only while its owner is on them too (or is the install's owner): a person
# taken off a project keeps no way in through their agent. One acting through
# a read-only token (Member#read_only?) changes nothing. Build a
# new Access per request or action; it caches roles and does not see
# membership changes made after it looked.
class Access
  def initialize(member)
    @member = member
    @roles = {}
  end

  def projects
    return Project.none unless active?
    return Project.all if @member.owner?

    on = Project.where(id: Membership.where(member: @member).select(:project_id))
    return on unless agent_with_an_owner_to_check?

    on.where(id: Membership.where(member_id: @member.owned_by_id).select(:project_id))
  end

  def see?(record)
    return see?(record.commentable) if comment?(record)

    project = project_of(record)
    return false unless active? && project&.persisted?

    (@member.owner? || role_on(project).present?) && !someone_elses_draft?(record)
  end

  def change?(record)
    project = project_of(record)
    see?(record) && !project.archived? && writer?(project) && !someone_elses_comment?(record) && !@member.read_only?
  end

  # A file attached to items is seen through them (an item's formatted text,
  # or a ProjectFile in Docs & Files); a fresh unattached one
  # (uploaded under a day ago, not yet saved into an item) by its uploader
  # alone; an older unattached one by no one, until it is purged.
  def see_file?(blob)
    return false unless active?

    items = Upload.items(blob)
    if items.empty?
      Upload.fresh?(blob) && Upload.uploader_id(blob) == @member.id
    else
      items.any? { |item| see?(item) }
    end
  end

  # Anyone active may upload a file; it is theirs alone until attached.
  def upload?
    active? && !@member.read_only?
  end

  # Narrows a scope of writing (messages or notes) to what the member may
  # see: everything published and their own drafts. Look records up through
  # it, inside a project found through #projects, so a draft is not found.
  def readable(scope)
    return scope.none unless active?

    scope.visible_to(@member)
  end

  def see!(record)
    see?(record) or raise NotAllowed, "you cannot see that"
  end

  def change!(record)
    change?(record) or raise NotAllowed, "you cannot change that"
  end

  # Any active person may start a project. An agent works in the projects it
  # is added to.
  def create_project?
    active? && @member.person?
  end

  # Starting an agent runs a program on its owner's machine (M9), so only its
  # owner, or a person its owner allows by name, starts it by assigning it.
  # Never another agent, the install's owner included only if allowed.
  def start?(agent)
    active? && @member.person? && agent&.agent? && agent.active? && agent.startable_by?(@member)
  end

  # Archiving and restoring are the only changes to an archived project.
  def restore?(project)
    see?(project) && project.archived? && writer?(project) && !@member.read_only?
  end

  private
    def active?
      @member.present? && @member.active?
    end

    def project_of(record)
      record.is_a?(Project) ? record : record&.project
    end

    def comment?(record)
      record.respond_to?(:commentable)
    end

    def someone_elses_comment?(record)
      comment?(record) && record.author_id != @member.id
    end

    def someone_elses_draft?(record)
      record.respond_to?(:draft?) && record.draft? && record.author_id != @member.id
    end

    def role_on(project)
      @roles.fetch(project.id) do
        @roles[project.id] = (Membership.find_by(project: project, member: @member)&.role if owner_on?(project))
      end
    end

    # An agent's owner must be on the project too; the install's owner is on every one.
    def owner_on?(project)
      !agent_with_an_owner_to_check? || Membership.exists?(project: project, member_id: @member.owned_by_id)
    end

    def agent_with_an_owner_to_check?
      @member.agent? && !@member.owned_by&.owner?
    end

    # A client role (later) would see but not write.
    def writer?(project)
      @member.owner? || role_on(project) == "member"
    end
end
