# Marking a project as a template others can start from, and unmarking it.
class Projects::TemplatesController < ApplicationController
  include ProjectScoped

  def create
    @project.mark_as_template(by: Current.member)
    redirect_to project_path(@project), notice: "Saved as a template. New projects can start from it.", status: :see_other
  end

  def destroy
    @project.mark_as_template(by: Current.member, template: false)
    redirect_to project_path(@project), notice: "No longer a template.", status: :see_other
  end
end
