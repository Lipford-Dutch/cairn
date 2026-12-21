# Pinning a project to the top of your own list, and unpinning it.
class Projects::PinsController < ApplicationController
  include ProjectScoped
  open_to_clients :create, :destroy
  self.personal_in_client_view = true

  def create
    @project.pin!(by: Current.member)
    redirect_back_or_to projects_path, status: :see_other
  end

  def destroy
    @project.unpin!(by: Current.member)
    redirect_back_or_to projects_path, status: :see_other
  end
end
