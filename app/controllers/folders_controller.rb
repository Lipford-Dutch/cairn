# Folders in a project's Docs & Files (v0.3): a folder's page (the same view
# as the top), making, renaming and deleting one. A folder is deleted only
# once it is empty.
class FoldersController < ApplicationController
  include ProjectScoped
  include VaultScoped
  before_action :set_folder, only: %i[ show edit update destroy ]

  def show
    @vault = build_vault(@folder)
    render "vault/show"
  end

  def new
    access.change!(@project)
    @folder = @project.folders.new(parent: folder_from(:parent_id))
  end

  def create
    @folder = Folder.make(project: @project, by: Current.member, name: folder_params[:name].to_s,
      parent: folder_from(:parent_id))
    if @folder.persisted?
      redirect_to vault_location(@folder.parent), notice: "Folder made.", status: :see_other
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
    access.change!(@folder)
  end

  def update
    if @folder.rename(by: Current.member, name: folder_params[:name].to_s)
      redirect_to project_folder_path(@project, @folder), notice: "Folder renamed.", status: :see_other
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    parent = @folder.parent
    if @folder.remove(by: Current.member)
      redirect_to vault_location(parent), notice: "Folder deleted.", status: :see_other
    else
      redirect_to project_folder_path(@project, @folder),
        alert: "Only an empty folder can be deleted. Move or delete what is in it first.", status: :see_other
    end
  end

  private
    def set_folder
      @folder = @project.folders.find(params[:id])
    end

    def folder_params
      params.expect(folder: [ :name ])
    end
end
