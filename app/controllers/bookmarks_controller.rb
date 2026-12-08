# A member's bookmarks (v0.2): the list, and the ribbon that toggles one. The
# record is found by type and id and must be one Access lets the member see;
# anything else is not found, so a bookmark never confirms that a record
# exists. A bookmark is found only among the member's own.
class BookmarksController < ApplicationController
  def index
    @bookmarks = Bookmark.visible_to(Current.member)
    render :popover, layout: false if turbo_frame_request_id == "bookmarks_popover"
  end

  def create
    @record = Bookmark.find_bookmarkable(params[:bookmarkable_type], params[:bookmarkable_id])
    raise ActiveRecord::RecordNotFound unless @record && access.see?(@record)

    @bookmark = Bookmark.add!(@record, by: Current.member)
    respond_with_button
  end

  def destroy
    @bookmark = Current.member.bookmarks.find(params[:id])
    @record = @bookmark.bookmarkable
    @bookmark.destroy!
    @bookmark = nil
    respond_with_button
  end

  private
    def respond_with_button
      respond_to do |format|
        format.turbo_stream { render :toggle }
        format.html { redirect_back_or_to bookmarks_path, status: :see_other }
      end
    end
end
