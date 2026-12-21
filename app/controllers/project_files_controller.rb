# Files uploaded straight to a project's Docs & Files (v0.3): uploading one
# or many at once, a file's page, editing its title and description, and
# deleting it. The bytes are fetched through FilesController, never here.
class ProjectFilesController < ApplicationController
  include ProjectScoped
  include VaultScoped
  open_to_clients :show
  before_action :set_project_file, only: %i[ show edit update destroy ]

  def show
  end

  def new
    access.change!(@project)
    @folder = folder_from(:folder_id)
  end

  def create
    @folder = folder_from(:folder_id)
    files = ProjectFile.upload(project: @project, by: Current.member, files: uploaded_files, folder: @folder)
    notice = files.one? ? "Uploaded #{files.first.filename}." : "Uploaded #{files.size} files."
    redirect_to vault_location(@folder), notice: notice, status: :see_other
  rescue Upload::Refused, ActiveRecord::RecordInvalid => error
    @error = error.message.upcase_first
    render :new, status: :unprocessable_entity
  end

  def edit
    access.change!(@project_file)
  end

  def update
    if @project_file.revise(by: Current.member, **params.expect(project_file: [ :title, :description, :visible_to_clients ]).to_h.symbolize_keys)
      redirect_to project_project_file_path(@project, @project_file), notice: "File saved.", status: :see_other
    else
      render :edit, status: :unprocessable_entity
    end
  end

  # Deleting moves it to the trash; it is deleted for good from there.
  def destroy
    folder = @project_file.folder
    @project_file.trash!(by: Current.member)
    redirect_to vault_location(folder), notice: "Moved to trash. Recoverable for 30 days.", status: :see_other
  end

  private
    def set_project_file
      @project_file = @project.project_files.not_trashed.find(params[:id])
      require_sight!(@project_file)
    end

    # Only real uploads: a field sent as text (or anything else) is ignored.
    def uploaded_files
      Array(params[:files]).select { |file| file.is_a?(ActionDispatch::Http::UploadedFile) }
    end
end
