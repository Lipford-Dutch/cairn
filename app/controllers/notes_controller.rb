# A project's notes: the ordered list, writing, reading and editing a note.
# Drafts are found only by their author; see Access#readable.
class NotesController < ApplicationController
  include ProjectScoped
  open_to_clients :index, :show
  before_action :set_note, only: %i[ show edit update ]

  def index
    visible = access.readable(@project.notes).includes(:author, :rich_text_body, :comments)
    @notes = visible.published.ordered
    @drafts = visible.drafts.order(updated_at: :desc)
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
      redirect_to [ @project, @note ], notice: @note.draft? ? "Draft saved. Only you can see it." : "Note saved."
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
    access.change!(@note)
  end

  def update
    if @note.revise(by: Current.member, publish: params[:publish].present?, **note_params)
      redirect_to [ @project, @note ], notice: @note.draft? ? "Draft saved." : "Note saved."
    else
      render :edit, status: :unprocessable_entity
    end
  end

  private
    def set_note
      @note = access.readable(@project.notes).find(params[:id])
    end

    # The Docs & Files folder a new note is written into (v0.3), or nil.
    def note_folder
      @project.folders.find(params[:folder_id]) if params[:folder_id].present?
    end

    def note_params
      params.expect(note: [ :title, :body ]).to_h.symbolize_keys
    end
end
