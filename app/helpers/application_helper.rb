module ApplicationHelper
  # The bottom dock's places, in order. Projects is current on the list
  # itself and marked for every page inside a project. The wide ones give way
  # on a phone, where the account menu holds them. A client-only account
  # gets Projects alone: the other places gather from team projects, so they
  # would always be empty (the inbox bell stays in the header).
  def dock_places
    projects = { label: "Projects", path: projects_path, icon: "folder",
      current: current_page?(projects_path) ? "page" : ("true" if request.path.start_with?("/projects/")) }
    return [ projects ] if access.client_only?

    [
      projects,
      { label: "Next", path: overview_path, icon: "compass" },
      { label: "Mine", path: assignments_path, icon: "user" },
      { label: "Calendar", path: calendar_path, icon: "calendar" },
      { label: "Mentions", path: mentions_path, icon: "at-sign", wide: true },
      { label: "Activity", path: activity_path, icon: "activity" },
      { label: "My notes", path: personal_notes_path, icon: "sticky-note", wide: true }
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
  # block's actions on the right.
  def page_header(title, crumbs: [], description: nil, title_options: {}, &actions)
    text = tag.div(class: "page-heading__text") do
      safe_join([ tag.h1(title, **title_options),
                  (tag.p(description, class: "page-heading__description") if description.present?) ].compact)
    end
    actions = capture(&actions) if actions
    header = tag.div(class: "page-heading") do
      safe_join([ text, (tag.div(actions, class: "actions page-heading__actions") if actions.present?) ].compact)
    end
    safe_join([ (breadcrumb(crumbs) if crumbs.any?), header ].compact)
  end

  # Projects › the project › whatever else is given.
  # A client (v0.4) reaches only the project page and items shown to them,
  # so their crumbs stop at the project.
  def project_crumbs(project, *more)
    more = [] if access.client_on?(project)
    [ [ "Projects", projects_path ], [ project.name, project_path(project) ], *more ]
  end

  def breadcrumb(crumbs)
    tag.nav(class: "breadcrumb", aria: { label: "Breadcrumb" }) do
      tag.ol { safe_join(crumbs.map { |name, path| tag.li(path ? link_to(name, path) : name) }) }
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
