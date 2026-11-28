# For controllers nested under a project: finds it through the access check,
# so a project the member is not on is not found.
module ProjectScoped
  extend ActiveSupport::Concern

  included do
    before_action :set_project
  end

  private
    def set_project
      @project = access.projects.find(params[:project_id])
    end
end
