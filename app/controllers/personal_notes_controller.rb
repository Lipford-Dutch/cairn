# The private scratchpad (v0.2): a member's own plain-text notes, and
# promoting one into a project as a note or a card. Notes are found only among
# the member's own, so another's is not found; the project to promote into is
# found through Access, and must be one the member may change.
class PersonalNotesController < ApplicationController
  before_action :set_personal_note, only: %i[ show edit update destroy promote ]

  def index
    @personal_notes = Current.member.personal_notes.pinned_first
  end

  def show
    @projects = access.projects.active.by_name.select { |project| access.change?(project) }
    @boards = Board.where(project: @projects).includes(:project).by_name
  end

  def new
    @personal_note = Current.member.personal_notes.new
  end

  def create
    @personal_note = Current.member.personal_notes.new(personal_note_params)
    if @personal_note.save
      redirect_to @personal_note, notice: "Note saved. Only you can see it."
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
  end

  def update
    if @personal_note.update(personal_note_params)
      redirect_to @personal_note, notice: "Note saved."
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @personal_note.destroy!
    redirect_to personal_notes_path, status: :see_other, notice: "Note deleted."
  end

  # Copies the note into a project as a note, or onto a board as a card; the
  # personal note stays.
  def promote
    if params[:as] == "card"
      board = Board.where(project_id: access.projects.select(:id)).find(params[:board_id])
      project = board.project
    else
      project = access.projects.find(params[:project_id])
    end
    record = @personal_note.promote!(project: project, as: params[:as] == "card" ? "card" : "note", board: board)
    if record.persisted?
      redirect_to Bookmark.path_for(record), status: :see_other, notice: "Copied into #{project.name}."
    else
      redirect_to @personal_note, status: :see_other, alert: record.errors.full_messages.to_sentence
    end
  end

  private
    def set_personal_note
      @personal_note = Current.member.personal_notes.find(params[:id])
    end

    def personal_note_params
      params.expect(personal_note: [ :title, :body, :pinned ])
    end
end
