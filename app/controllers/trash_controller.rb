# A project's 30-day soft-delete Trash Bin: list trashed items, move an active
# item to trash, restore a trashed item, or permanently delete one.
class TrashController < ApplicationController
  include ProjectScoped

  def index
    @trash = TrashBin.new(@project, Current.member)
    @entries = @trash.entries
  end

  def create
    record = TrashBin.new(@project, Current.member).find_active(params[:kind], params[:id])
    raise ActiveRecord::RecordNotFound unless record

    access.change!(record)
    destination = return_path_for(record)
    record.trash!(by: Current.member)
    redirect_to destination, notice: "Moved to trash. Recoverable for 30 days.", status: :see_other
  end

  def restore
    record = TrashBin.new(@project, Current.member).find_trashed(params[:kind], params[:id])
    raise ActiveRecord::RecordNotFound unless record

    access.change_trashed!(record)
    record.restore_from_trash!(by: Current.member)
    redirect_to project_trash_path(@project), notice: "Restored \"#{record.title}\".", status: :see_other
  end

  def destroy
    record = TrashBin.new(@project, Current.member).find_trashed(params[:kind], params[:id])
    raise ActiveRecord::RecordNotFound unless record

    access.change_trashed!(record)
    title = record.title
    record.purge!(by: Current.member)
    redirect_to project_trash_path(@project), notice: "Permanently deleted \"#{title}\".", status: :see_other
  end

  private
    def return_path_for(record)
      case record
      when Card then project_board_path(@project, record.board)
      when Todo then project_todo_list_path(@project, record.todo_list)
      when Message then project_messages_path(@project)
      when Note then project_notes_path(@project)
      when ProjectFile, ProjectLink
        record.folder ? project_folder_path(@project, record.folder) : project_vault_path(@project)
      else
        project_path(@project)
      end
    end
end
