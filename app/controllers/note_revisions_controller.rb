# A published note's history (v0.3): its earlier versions, what changed in
# each, and restoring one. The note is found through Access#readable, so a
# draft or another project's note is not found.
class NoteRevisionsController < ApplicationController
  include ProjectScoped
  before_action :set_note
  before_action :set_revision, only: %i[ show restore ]

  def index
    @revisions = @note.revisions.includes(editor: :owned_by).to_a.reverse
  end

  def show
    later = @note.revisions.where("created_at > ? OR (created_at = ? AND id > ?)", @revision.created_at, @revision.created_at, @revision.id)
      .chronological.first
    @next_title, @next_text, @next_label = later ? [ later.title, later.body_plain, "the version after it" ] :
      [ @note.title, @note.body&.to_plain_text.to_s, "the current version" ]
    @diff = NoteRevision::Diff.lines(@revision.body_plain, @next_text)
  end

  def restore
    if @revision.restore!(by: Current.member)
      redirect_to project_note_path(@project, @note), notice: "Restored the version from #{l(@revision.created_at, format: :cairn)}.",
        status: :see_other
    else
      redirect_to project_note_revision_path(@project, @note, @revision),
        alert: @note.errors.full_messages.to_sentence.presence || "That version could not be restored.", status: :see_other
    end
  end

  private
    def set_note
      @note = access.readable(@project.notes).published.find(params[:note_id])
    end

    def set_revision
      @revision = @note.revisions.find(params[:id])
    end
end
