# The in-app inbox (v0.2): the member's notifications, opening one (which
# marks it read and goes to its item), and marking them all read. A
# notification is found only among the member's own.
class InboxController < ApplicationController
  def index
    @inbox = Notification::Inbox.new(Current.member, filter: params[:filter])
    if turbo_frame_request_id == "inbox_popover"
      @notifications = Notification::Inbox.new(Current.member, limit: 8).notifications
      render :popover, layout: false
    end
  end

  def read
    notification = Current.member.notifications.find(params[:id])
    notification.mark_read!
    redirect_to notification.safe_path, status: :see_other
  end

  def read_all
    Notification.mark_all_read!(Current.member)
    redirect_back_or_to inbox_path, status: :see_other, notice: "Everything is marked read."
  end
end
