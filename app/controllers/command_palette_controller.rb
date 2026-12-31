# The command palette (v0.2). The <dialog> in the header loads this page's
# results frame as the member types; visited on its own it is a plain page
# with a field, so it works without JavaScript.
class CommandPaletteController < ApplicationController
  helper_method :coded

  def show
    @palette = CommandPalette.new(
      Current.member,
      params[:q],
      project_id: params[:project_id],
      create: params[:create],
      target_project_id: params[:target_project_id],
      board_id: params[:board_id],
      todo_list_id: params[:todo_list_id]
    )
  end
end
