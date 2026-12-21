# A project's docs (the model is Note): writing, reading and editing one.
# Docs live in Docs & Files, so the old list of notes sends you there, to
# its docs. Drafts are found only by their author; see Access#readable.
class NotesController < ApplicationController
  include ProjectScoped
  open_to_clients :index, :show
  before_action :set_note, only: %i[ show edit update ]

  def index
    redirect_to project_vault_path(@project, type: "docs")
  end

  def show
  end

  def new
    access.change!(@project)
    @note = @project.notes.new(folder: note_folder)
  end

  def create
    @note = Note.write(project: @project, by: Current.member, draft: params[:draft].present?, folder: note_folder, **note_params)
    if @note.persisted?
      redirect_to [ @project, @note ], notice: @note.draft? ? "Draft saved. Only you can see it." : "Doc saved."
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
    access.change!(@note)
  end

  def update
    if @note.revise(by: Current.member, publish: params[:publish].present?, **note_params)
      redirect_to [ @project, @note ], notice: @note.draft? ? "Draft saved." : "Doc saved."
    else
      render :edit, status: :unprocessable_entity
    end
  end

  private
    def set_note
      @note = access.readable(@project.notes).find(params[:id])
    end

    # The Docs & Files folder a new doc is written into (v0.3), or nil.
    def note_folder
      @project.folders.find(params[:folder_id]) if params[:folder_id].present?
    end

    def note_params
      params.expect(note: [ :title, :body ]).to_h.symbolize_keys
    end
end
