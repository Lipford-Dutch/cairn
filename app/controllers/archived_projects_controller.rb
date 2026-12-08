# The archived projects you can see, kept out of the main list.
class ArchivedProjectsController < ApplicationController
  def index
    @projects = access.projects.archived.by_name.includes(memberships: { member: :owned_by }).to_a
    @project_summary = Project::IndexSummary.for(@projects)
  end
end
