# The one access check. Every web controller, and later the HTTP API and the MCP
# endpoint, asks it on behalf of the member acting, whether a person or an agent:
#
#   access = Access.new(member)
#   access.see?(record)      # may they read it?
#   access.change?(record)   # may they edit it? Always false in an archived project
#   access.see!(record)      # the same two, raising NotAllowed instead of false
#   access.change!(record)
#   access.in_trash?(record) # is it, or the item it hangs off, in the trash?
#   access.change_trashed?(record)  # may they restore it, or delete it for good?
#   access.projects          # every project they can see, as a scope to find in
#   access.readable(scope)   # narrows messages or notes to those they can see
#   access.see_file?(blob)   # may they fetch this stored file?
#   access.start?(agent)     # may they start this agent working by assigning it?
#   access.comment_on?(record)  # may they comment on it? (a client may, on what they see)
#   access.revoke_share?(link)  # may they revoke this public share link?
#   access.client_on?(project)  # are they a client there?
#   access.team_projects     # the projects they are on as a team member
#   access.client_only?      # a client somewhere and on no team?
#   access.client_view?(project)  # a team member looking at it as a client would
#   access.create_folder?    # may they make a project folder?
#   access.manage_folder?(folder)  # may they rename or delete it?
#   access.folders           # the project folders shown to them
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
# An item in the trash, and what hangs off it (its steps, its comments), is
# changed and commented on by no one, and its files are fetched by no one,
# until it is restored. #see? stays true for it, as the Trash Bin lists it.
# An agent is a member like any other, seeing only the projects it is on, and
# only while its owner is on them too (or is the install's owner): a person
# taken off a project keeps no way in through their agent. One acting through
# a read-only token (Member#read_only?) changes nothing. Build a
# new Access per request or action; it caches roles and does not see
# membership changes made after it looked.
#
# A team member may look at one project as a client would ("View as client"):
# built with client_view: that project's id (by default the one switched on
# for the signed-in person, Current.client_view_id), Access answers for it
# exactly as for a client on it, and changes nothing there, not even a
# comment. It is ignored unless they really are on the project's team (or
# own Cairn).
#
# Only a Member is granted anything. A connected app (Link::Connection, Link
# v1) is its own kind of principal, never a member: built for one, every
# check here is false, so it can never see, change or start anything through
# Access, and above all never start an agent (SPEC §2.5, §12.1). What a
# connection may do is its scopes, checked on its own routes.
class Access
  # client_view defaults to the one switched on for the signed-in person in
  # this request (Current.client_view_id), so every check made for them, in
  # a controller or a model, answers alike.
  def initialize(member, client_view: :current)
    @member = member
    @roles = {}
    client_view = (Current.client_view_id if member.is_a?(Member) && Current.member&.id == member.id) if client_view == :current
    @client_view_id = client_view.to_i if client_view.present?
  end

  def projects
    return Project.none unless active?
    return Project.all if @member.owner?

    on = Project.where(id: Membership.where(member: @member).select(:project_id))
    return on unless agent_with_an_owner_to_check?

    on.where(id: Membership.team.where(member_id: @member.owned_by_id).select(:project_id))
  end

  # The projects they see as a team member, leaving out those they are a
  # client on. Pages that gather items across projects by project (what is
  # next, assignments, the calendar) start here, so a client's project lends
  # them nothing it has not shown.
  def team_projects
    ids = client_project_ids
    ids.empty? ? projects : projects.where.not(id: ids)
  end

  # What project's clients may read in its history.
  def client_sight(project)
    (@client_sights ||= {})[project.id] ||= Event::ClientSight.new(project)
  end

  # Is this member a client on project? Never the install's owner, except
  # in a client view of it.
  def client_on?(project)
    return false unless active? && project.present?

    client_view?(project) || (!@member.owner? && role_on(project) == "client")
  end

  # Looking at project as a client would, in a client view of it.
  def client_view?(project)
    return false unless @client_view_id && project.present? && project.id == @client_view_id && active? && @member.person?

    @member.owner? || role_on(project) == "member"
  end

  # On the project as a team member (or the install's owner).
  def team_on?(project)
    see?(project) && !client_on?(project)
  end

  def see?(record)
    return see?(record.commentable) if comment?(record)

    project = project_of(record)
    return false unless active? && project&.persisted?

    return false unless @member.owner? || role_on(project).present?
    return false if someone_elses_draft?(record)
    return false if client_view?(project) && record.respond_to?(:draft?) && record.draft?

    client_on?(project) ? shown_to_clients?(record) : true
  end

  def change?(record)
    !in_trash?(record) && change_trashed?(record)
  end

  # What change? would be were the record not in the trash: only for putting
  # it there, restoring it and deleting it for good (Trashable).
  def change_trashed?(record)
    project = project_of(record)
    return false unless see?(record) && !project.archived? && !read_only_on?(project)
    return false if archived_board?(record)
    return record.author_id == @member.id && commentable_by?(record.commentable, project) if comment?(record)

    writer?(project)
  end

  # Is the record in the trash, or what it hangs off: a step's card, or what a
  # comment is on?
  def in_trash?(record)
    item = TrashBin.item_of(record)
    item.respond_to?(:trashed?) && item.trashed?
  end

  # Commenting on an item: whoever may change it, and a client on what they see.
  def comment_on?(record)
    project = project_of(record)
    return false unless see?(record) && !in_trash?(record) && !project.archived? && !read_only_on?(project)
    return false if archived_board?(record)

    commentable_by?(record, project)
  end

  # Revoking a public link takes something away rather than changing its
  # item, so it is allowed where change? would be, even on an archived board.
  def revoke_share?(link)
    item = link&.shareable
    project = project_of(item)
    return false unless item.present? && see?(item) && !project.archived? && !read_only_on?(project)

    writer?(project)
  end

  # A file attached to items is seen through them (an item's formatted text,
  # or a ProjectFile in Docs & Files); a fresh unattached one
  # (uploaded under a day ago, not yet saved into an item) by its uploader
  # alone; an older unattached one by no one, until it is purged. An item in
  # the trash shows its files to no one until it is restored.
  def see_file?(blob)
    return false unless active?

    items = Upload.items(blob)
    if items.empty?
      Upload.fresh?(blob) && Upload.uploader_id(blob) == @member.id
    else
      items.any? { |item| see?(item) && !in_trash?(item) }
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

    scope = scope.visible_to(@member)
    ids = client_project_ids
    return scope if ids.empty?

    table = scope.arel_table
    shown = table[:visible_to_clients].eq(true)
    # A client has no drafts, so a client view shows none of the viewer's.
    shown = shown.and(table[:published_at].not_eq(nil).or(table[:project_id].not_eq(@client_view_id))) if ids.include?(@client_view_id)
    scope.where(shown.or(table[:project_id].not_in(ids)))
  end

  def see!(record)
    see?(record) or raise NotAllowed, "you cannot see that"
  end

  # Asks the database again whether it is in the trash: the record may have
  # been loaded before someone else put it there.
  def change!(record)
    (change?(record) && !TrashBin.holds?(record)) or raise NotAllowed, "you cannot change that"
  end

  def change_trashed!(record)
    change_trashed?(record) or raise NotAllowed, "you cannot change that"
  end

  # Any active person who is not a client-only account may start a project.
  # An agent works in the projects it is added to, and starts one only when
  # its owner switched that on and may start projects too.
  def create_project?
    return false if !active? || @member.read_only?
    return @member.create_project? && Access.new(@member.owned_by).create_project? if @member.agent?

    !client_only?
  end

  # Project folders (v0.4.1) group projects on the projects page. Whoever may
  # start a project may make one, if not acting through a read-only token.
  def create_folder?
    active? && @member.person? && create_project?
  end

  # A folder is renamed or deleted by its maker or the install's owner.
  def manage_folder?(folder)
    create_folder? && folder.present? && (@member.owner? || folder.created_by_id == @member.id)
  end

  def manage_folder!(folder)
    manage_folder?(folder) or raise NotAllowed, "you cannot change that folder"
  end

  # The folders shown to them: those holding a project they see, and their
  # own. The install's owner sees every one. A folder's name is all it shows
  # of projects they cannot see.
  def folders
    return ProjectFolder.none unless active?
    return ProjectFolder.all if @member.owner?

    ProjectFolder.where(id: projects.where.not(project_folder_id: nil).select(:project_folder_id))
      .or(ProjectFolder.where(created_by_id: @member.id))
  end

  # Starting an agent runs a program on its owner's machine (M9), so only its
  # owner, or a person its owner allows by name, starts it by assigning it.
  # Never another agent, the install's owner included only if allowed, and
  # never through a personal access token made without the start_agents scope.
  def start?(agent)
    return false if @member.is_a?(Link::Connection)

    active? && @member.person? && !@member.read_only? && @member.starts_agents? && agent&.agent? && agent.active? && agent.startable_by?(@member)
  end

  # A client-only account (Member#client_account): a person who became a
  # client while on no team, until the install's owner puts them on one, even
  # after they leave every project. They start nothing, and pages built from
  # team projects hold nothing for them.
  def client_only?
    return false if !active? || @member.owner? || !@member.person?
    return @client_only if defined?(@client_only)

    @client_only = Member.where(id: @member.id).pick(:client_account) == true
  end

  # Archiving and restoring are the only changes to an archived project.
  def restore?(project)
    see?(project) && project.archived? && writer?(project) && !read_only_on?(project)
  end

  private
    def active?
      @member.is_a?(Member) && @member.active?
    end

    def project_of(record)
      record.is_a?(Project) ? record : record&.project
    end

    def archived_board?(record)
      target = comment?(record) ? record.commentable : record
      board = target.is_a?(Board) ? target : target.try(:board)
      board.is_a?(Board) && board.archived?
    end

    def comment?(record)
      record.respond_to?(:commentable)
    end

    def commentable_by?(item, project)
      writer?(project) || client_on?(project)
    end

    # What a client may see in a project they are a client on: the project,
    # and items shown to clients with what hangs off them. Nothing else.
    def shown_to_clients?(record)
      case record
      when Project then true
      when Card, TodoList, Message, Note, ProjectFile, ProjectLink then record.visible_to_clients?
      when Step then record.card.visible_to_clients?
      when Todo then record.todo_list.visible_to_clients?
      else false
      end
    end

    def client_project_ids
      return [] unless active?

      @client_project_ids ||= begin
        ids = @member.owner? ? [] : Membership.where(member: @member, role: "client").pluck(:project_id)
        ids << @client_view_id if @client_view_id && client_view?(Project.find_by(id: @client_view_id))
        ids.uniq
      end
    end

    # A read-only token changes nothing anywhere; a client view nothing in its project.
    def read_only_on?(project)
      @member.read_only? || client_view?(project)
    end

    def someone_elses_draft?(record)
      record.respond_to?(:draft?) && record.draft? && record.author_id != @member.id
    end

    def role_on(project)
      @roles.fetch(project.id) do
        @roles[project.id] = (Membership.find_by(project: project, member: @member)&.role if owner_on?(project))
      end
    end

    # An agent's owner must be on the project too, on the team; the install's
    # owner is on every one. A client's agent has no way in: its owner sees only what is shown to them.
    def owner_on?(project)
      !agent_with_an_owner_to_check? || Membership.team.exists?(project: project, member_id: @member.owned_by_id)
    end

    def agent_with_an_owner_to_check?
      @member.agent? && !@member.owned_by&.owner?
    end

    # A client sees what is shown to them but does not write.
    def writer?(project)
      return false if client_view?(project)

      @member.owner? || role_on(project) == "member"
    end
end
