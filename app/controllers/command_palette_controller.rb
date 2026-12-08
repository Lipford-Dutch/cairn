# The command palette (v0.2). The <dialog> in the header loads this page's
# results frame as the member types; visited on its own it is a plain page
# with a field, so it works without JavaScript.
class CommandPaletteController < ApplicationController
  def show
    @palette = CommandPalette.new(Current.member, params[:q])
  end
end
