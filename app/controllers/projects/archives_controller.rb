# Archiving a project (create) and restoring it (destroy).
class Projects::ArchivesController < ApplicationController
  include ProjectScoped

  def create
    @project.archive!(by: Current.member)
    redirect_to @project, notice: "Project archived. It is read-only until restored.", status: :see_other
  end

  def destroy
    @project.restore!(by: Current.member)
    redirect_to @project, notice: "Project restored.", status: :see_other
  end
end
