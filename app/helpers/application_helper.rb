module ApplicationHelper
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
