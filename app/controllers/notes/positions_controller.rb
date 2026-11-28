# Moving a note one place up or down the project's list.
class Notes::PositionsController < ApplicationController
  include ProjectScoped

  def update
    note = access.readable(@project.notes).find(params[:note_id])
    note.move!(params[:direction], by: Current.member)
    redirect_to project_notes_path(@project, anchor: helpers.dom_id(note)), status: :see_other
  rescue ArgumentError
    head :bad_request
  end
end
