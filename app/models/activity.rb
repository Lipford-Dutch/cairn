# The activity feed: what changed, newest first, in one project or across
# every project a member can see. What each event names is checked with Access, so
# the feed never shows more than its reader could open.
#
#   feed = Activity.new(member, project: nil)   # nil for every project
#   feed.events(before: id)                     # a page, newest first
#   feed.older                                  # the id to pass for the next page, or nil
class Activity
  PAGE = 50

  def initialize(member, project: nil)
    @access = Access.new(member)
    @project = project
  end

  def events(before: nil, limit: PAGE)
    scope = Event.where(project_id: @project ? @project.id : @access.projects.select(:id)).for_people.newest_first
    scope = scope.where(id: ...before.to_i) if before.present? && before.respond_to?(:to_i)
    page = scope.limit(limit).includes({ actor: :owned_by }, { assignee: :owned_by }, { token: :member }, :project, :eventable, :blocker).to_a
    @older = page.size == limit ? page.last.id : nil
    ItemProjects.preload(page.flat_map { |event| [ event.eventable, event.blocker ] })
    page.select { |event| event.seen_by?(@access) }
  end

  def older
    @older
  end
end
