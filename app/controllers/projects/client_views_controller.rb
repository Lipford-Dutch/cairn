# "View as client": a team member switches a project, in this browser, to
# show its pages as a client on it would see them, read-only, and back.
# Access does the work (Access#client_view?); this only keeps the choice.
class Projects::ClientViewsController < ApplicationController
  def create
    project = access.projects.find(params[:project_id])
    raise ActiveRecord::RecordNotFound unless access.team_on?(project) && Current.member.person? && project.memberships.client.exists?

    session[:client_view] = { "member_id" => Current.member.id, "project_id" => project.id }
    redirect_to project_path(project), status: :see_other
  end

  def destroy
    session.delete(:client_view)
    project = Access.new(Current.member).projects.find(params[:project_id])
    redirect_to project_path(project), notice: "Back to the team view.", status: :see_other
  end
end
