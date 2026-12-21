module ApplicationHelper
  # The bottom dock's places, in order (D11: each thing has one way in from
  # the shell). Projects is current on the list itself and marked for every
  # page inside a project. Mentions is the inbox's filter; My notes and
  # Bookmarks are in the account menu. A client-only account gets Projects
  # alone: the other places gather from team projects, so they would always
  # be empty (the inbox bell stays in the header).
  def dock_places
    projects = { label: "Projects", path: projects_path, icon: "folder",
      current: current_page?(projects_path) ? "page" : ("true" if request.path.start_with?("/projects/")) }
    return [ projects ] if access.client_only?

    [
      projects,
      { label: "Next", path: overview_path, icon: "compass" },
      { label: "Mine", path: assignments_path, icon: "user" },
      { label: "Calendar", path: calendar_path, icon: "calendar" },
      { label: "Agents", path: agents_path, icon: "plug", current: ("page" if request.path.start_with?("/agents")) },
      { label: "Activity", path: activity_path, icon: "activity" }
    ].each { |place| place[:current] = ("page" if current_page?(place[:path])) unless place.key?(:current) }
  end

  # A <time> the local-time controller rewrites in the reader's own zone
  # ("5m ago", "Yesterday 4:30pm", "Dec 8"), with the exact moment in its
  # title. The server's absolute text (docs/DESIGN.md) stays as the fallback.
  def local_time_tag(time, format: :cairn, **options)
    return unless time

    tag.time(l(time, format: format), datetime: time.iso8601, class: options.delete(:class),
      title: l(time, format: :cairn), **options)
  end

  # The top of a page (docs/DESIGN.md section 7): a breadcrumb of [name, path]
  # pairs, then the title row with an optional description on the left and the
  # block's actions on the right. A page inside a project (one whose crumbs
  # came from project_crumbs, or given tools:) ends its actions with the
  # project's Tools menu, so every project page has the same frame.
  def page_header(title, crumbs: [], description: nil, title_options: {}, tools: @page_project, &actions)
    text = tag.div(class: "page-heading__text") do
      safe_join([ tag.h1(title, **title_options),
                  (tag.p(description, class: "page-heading__description") if description.present?) ].compact)
    end
    actions = capture(&actions) if actions
    tools = nil if tools && (!tools.persisted? || turbo_frame_request?)
    actions = safe_join([ actions, render("projects/tools_menu", project: tools) ].compact) if tools
    @project_frame = true if tools
    header = tag.div(class: "page-heading") do
      safe_join([ text, (tag.div(actions, class: "actions page-heading__actions") if actions.present?) ].compact)
    end
    safe_join([ (breadcrumb(crumbs) if crumbs.any?), header ].compact)
  end

  # The header of a project's own page or one of its tools (Project Hub,
  # Boards, To-dos...): Projects › the project, the tool's name as the h1,
  # the page's actions, the Tools menu. See projects/_header.
  def project_header(project, current, title: nil, crumbs: [], description: nil, &actions)
    actions = capture(&actions) if actions
    render "projects/header", project: project, current: current, title: title, crumbs: crumbs, description: description, actions: actions
  end

  # Projects › the project › whatever else is given.
  # A client (v0.4) reaches only the project page and items shown to them,
  # so their crumbs stop at the project.
  def project_crumbs(project, *more)
    @page_project = project
    more = [] if access.client_on?(project)
    [ [ "Projects", projects_path ], [ project.name, project_path(project) ], *more ]
  end

  # The tools a project's Tools menu lists, as [key, label, path, icon]:
  # every tool it has on, once. A client gets the project page and the
  # tools that show them anything.
  def project_tools(project)
    return client_project_tools(project) if access.client_on?(project)

    tools = [ [ :overview, "Overview", project_path(project), "compass" ] ]
    tools << [ :boards, "Boards", project_boards_path(project), "list-checks" ] if project.tool_enabled?(:boards)
    tools << [ :todos, "To-dos", project_todo_lists_path(project), "check" ] if project.tool_enabled?(:todos)
    if project.milestones.exists? || project_tool_key == :milestones
      tools << [ :milestones, "Milestones", project_milestones_path(project), "flag" ]
    end
    tools << [ :vault, "Docs & Files", project_vault_path(project), "folder" ] if project.tool_enabled?(:vault)
    tools << [ :messages, "Messages", project_messages_path(project), "message-square" ] if project.tool_enabled?(:messages)
    tools << [ :calendar, "Calendar", project_calendar_path(project), "calendar" ] if project.tool_enabled?(:calendar)
    tools << [ :check_ins, "Check-ins", project_check_ins_path(project), "repeat" ] if project.tool_enabled?(:check_ins)
    if project.tool_enabled?(:boards) || project.tool_enabled?(:todos)
      tools << [ :hill_chart, "Hill chart", project_hill_chart_path(project), "zap" ]
    end
    tools << [ :activity, "Activity", project_activity_path(project), "history" ]
    tools << [ :people, "People", project_people_path(project), "users" ]
  end

  def client_project_tools(project)
    tools = [ [ :overview, "Overview", project_path(project), "compass" ] ]
    tools << [ :messages, "Messages", project_messages_path(project), "message-square" ] if project.tool_enabled?(:messages)
    tools << [ :vault, "Docs & Files", project_vault_path(project), "folder" ] if project.tool_enabled?(:vault)
    tools
  end

  # Which tool the page being drawn belongs to, from the controller unless given.
  PROJECT_TOOL_KEYS = {
    "boards" => :boards, "cards" => :boards, "columns" => :boards, "automations" => :boards,
    "todo_lists" => :todos, "todos" => :todos, "archived_todo_lists" => :todos,
    "milestones" => :milestones,
    "vault" => :vault, "notes" => :vault, "folders" => :vault, "project_files" => :vault,
    "project_links" => :vault, "note_revisions" => :vault,
    "messages" => :messages, "calendars" => :calendar, "calendar_events" => :calendar,
    "check_ins" => :check_ins, "check_in_answers" => :check_ins, "hill_charts" => :hill_chart,
    "events" => :activity, "memberships" => :people
  }.freeze

  def project_tool_key(current = nil)
    return current if current
    return :overview if controller_name == "projects" && action_name == "show"

    PROJECT_TOOL_KEYS[controller_name]
  end

  # The tool's name, as the h1 of its page.
  def project_tool_label(project, key)
    project_tools(project).find { |tool_key, *| tool_key == key }&.second ||
      { hill_chart: "Hill chart", milestones: "Milestones" }.fetch(key, key.to_s.humanize)
  end

  def breadcrumb(crumbs)
    tag.nav(class: "breadcrumb", aria: { label: "Breadcrumb" }) do
      tag.ol { safe_join(crumbs.map { |name, path| tag.li(path ? link_to(name, path) : name) }) }
    end
  end

  # A page form's buttons (D10): its one submit, then Cancel beside it, back
  # to where the person came from. The submit's word follows one rule:
  # "Create <thing>" on a page that makes something, "Add <thing>" for an
  # inline add, "Post" for messages and comments, "Save" for edits.
  def form_actions(form, submit, cancel:, **options)
    tag.div(class: "actions form-actions") do
      safe_join([ form.submit(submit, class: "button", **options),
                  link_to("Cancel", cancel, class: "button button--secondary") ])
    end
  end

  # Where Cancel on a message or doc form goes: back to it, or to where a
  # new one would have been listed.
  def writing_cancel_path(project, writing)
    if writing.persisted? then polymorphic_path([ project, writing ])
    elsif writing.is_a?(Message) then project_messages_path(project)
    else vault_location(project, writing.try(:folder))
    end
  end

  # A section's heading with its small actions on the right ("New list", "All activity").
  def section_header(title, id: nil, &actions)
    actions = capture(&actions) if actions
    tag.div(class: "section-heading") do
      safe_join([ tag.h2(title, id: id), (tag.div(actions, class: "actions") if actions.present?) ].compact)
    end
  end
end
