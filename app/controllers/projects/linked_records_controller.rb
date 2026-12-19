# The chips on a project's header for records it is linked to in connected
# apps (Link v1, SPEC §11.3), such as the deal it was started from. Loaded
# after the page, so a slow peer never holds it up, and shown to the
# project's team only: never to a client.
class Projects::LinkedRecordsController < ApplicationController
  include ProjectScoped

  def show
    raise ActiveRecord::RecordNotFound unless access.team_on?(@project)

    links = Link::ExternalLink.linked_to(@project).to_a
    Link::RemotePreviews.refresh(links)
    render partial: "projects/linked_records", locals: { project: @project, links: links, frame: true }
  end
end
