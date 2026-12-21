# Links in a project's Docs & Files (v0.3): adding one, its page, editing it
# and deleting it. Only http:// and https:// addresses are taken (ProjectLink).
class ProjectLinksController < ApplicationController
  include ProjectScoped
  include VaultScoped
  open_to_clients :show
  before_action :set_project_link, only: %i[ show edit update destroy ]

  def show
  end

  def new
    access.change!(@project)
    @project_link = @project.project_links.new(folder: folder_from(:folder_id))
  end

  def create
    @project_link = ProjectLink.add(project: @project, by: Current.member, folder: folder_from(:folder_id), **link_params)
    if @project_link.persisted?
      redirect_to vault_location(@project_link.folder), notice: "Link added.", status: :see_other
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
    access.change!(@project_link)
  end

  def update
    if @project_link.revise(by: Current.member, **link_params)
      redirect_to project_project_link_path(@project, @project_link), notice: "Link saved.", status: :see_other
    else
      render :edit, status: :unprocessable_entity
    end
  end

  # Deleting moves it to the trash; it is deleted for good from there.
  def destroy
    folder = @project_link.folder
    @project_link.trash!(by: Current.member)
    redirect_to vault_location(folder), notice: "Moved to trash. Recoverable for 30 days.", status: :see_other
  end

  private
    def set_project_link
      @project_link = @project.project_links.not_trashed.find(params[:id])
      require_sight!(@project_link)
    end

    def link_params
      params.expect(project_link: [ :title, :url, :description, :visible_to_clients ]).to_h.symbolize_keys
    end
end
