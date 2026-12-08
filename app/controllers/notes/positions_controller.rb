# Moving a note in the project's list (by drag-and-drop position or up/down direction).
class Notes::PositionsController < ApplicationController
  include ProjectScoped

  def update
    note = access.readable(@project.notes).find(params[:note_id])
    if params[:position].present?
      note.move_to!(params[:position], by: Current.member)
    else
      note.move!(params[:direction], by: Current.member)
    end
    respond_to do |format|
      format.html { redirect_to project_notes_path(@project, anchor: helpers.dom_id(note)), status: :see_other }
      format.json { head :no_content }
    end
  rescue ArgumentError
    head :bad_request
  end
end
