# GitHub link status, for the card rail and the board's card tiles (v0.4).
module IntegrationsHelper
  # "#52 · Open · CI passing" as a quiet chip; compact fits it on a tile.
  def github_status_chip(link, compact: false)
    classes = [ "gh-chip", "gh-chip--#{link.state}", ("gh-chip--ci-#{link.ci_status}" if link.ci_status), ("gh-chip--compact" if compact) ]
    title = [ link.repo, link.title.presence, link.label ].compact.join(" · ")
    tag.span(class: classes, title: title) do
      safe_join([ icon("git-pull-request"), tag.span(link.label) ])
    end
  end
end
