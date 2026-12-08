# Project folders on the projects page: making, renaming and deleting one,
# and putting a project in one. The rules live in ProjectFolder, Project and
# Access; deleting a folder keeps every project that was in it.
class ProjectFoldersController < ApplicationController
  before_action :set_folder, only: %i[ update destroy ]

  def create
    folder = ProjectFolder.make(by: Current.member, name: params.expect(project_folder: [ :name ])[:name])
    if folder.persisted?
      redirect_to projects_path(folder: folder.id), notice: "Folder made.", status: :see_other
    else
      redirect_to projects_path, alert: folder.errors.full_messages.to_sentence, status: :see_other
    end
  end

  def update
    if @folder.rename(by: Current.member, name: params.expect(project_folder: [ :name ])[:name])
      redirect_to projects_path(folder: @folder.id), notice: "Folder renamed.", status: :see_other
    else
      redirect_to projects_path(folder: @folder.id), alert: @folder.errors.full_messages.to_sentence, status: :see_other
    end
  end

  def destroy
    @folder.remove(by: Current.member)
    redirect_to projects_path, notice: "Folder deleted. Its projects are still here.", status: :see_other
  end

  # Puts a project in a folder, or takes it out with a blank folder.
  def place
    project = access.projects.find(params[:project_id])
    raise ActiveRecord::RecordNotFound if access.client_on?(project)

    folder_id = params.expect(project: [ :project_folder_id ])[:project_folder_id]
    folder = access.folders.find(folder_id) if folder_id.present?
    project.file_in(folder, by: Current.member)
    redirect_back_or_to projects_path(folder: folder&.id),
      notice: folder ? "Moved to #{folder.name}." : "Taken out of its folder.", status: :see_other
  end

  private
    def set_folder
      @folder = access.folders.find(params[:id])
    end
end
