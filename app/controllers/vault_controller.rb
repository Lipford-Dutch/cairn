# A project's Docs & Files (v0.3): the top of it, and reordering and moving
# what is in it. A folder's own page is FoldersController#show, which shows
# the same view. Everything is found through the project the member can see.
class VaultController < ApplicationController
  include ProjectScoped
  include VaultScoped
  # A client sees the docs, files and links shown to them, as one list.
  open_to_clients :show

  def show
    @vault = build_vault(nil)
    render "vault/show"
  end

  # Saves the manual order of one folder (or the top): keys[] for its docs,
  # files and links, or folder_ids[] for the folders inside it.
  def reorder
    folder = params[:folder_id].present? ? @project.folders.find(params[:folder_id]) : nil
    if params.key?(:folder_ids)
      Vault.reorder_folders!(project: @project, parent: folder, ids: Array(params[:folder_ids]), by: Current.member)
    else
      Vault.reorder!(project: @project, folder: folder, keys: Array(params[:keys]), by: Current.member)
    end
    respond_to do |format|
      format.json { head :no_content }
      format.html { redirect_to vault_location(folder), status: :see_other }
    end
  end

  # Moves a doc, file or link (item=note-3) or a folder (folder=5) into
  # another folder of the project (to=7), or to the top (to blank).
  def move
    to = params[:to].present? ? @project.folders.find(params[:to]) : nil
    if params[:folder].present?
      folder = @project.folders.find(params[:folder])
      from = folder.parent
      if folder.move_to!(to, by: Current.member)
        redirect_to vault_location(to), notice: "Moved #{folder.name}.", status: :see_other
      else
        redirect_to vault_location(from), alert: folder.errors.full_messages.to_sentence, status: :see_other
      end
    else
      item = Vault.find_item(@project, params[:item], access) or raise ActiveRecord::RecordNotFound
      item.move_to_folder!(to, by: Current.member)
      redirect_to vault_location(to), notice: "Moved #{item.title}.", status: :see_other
    end
  end
end
