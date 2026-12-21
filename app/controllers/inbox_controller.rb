# The in-app inbox (v0.2): the member's notifications, opening one (which
# marks it read and goes to its item), and marking them all read. A
# notification is found only among the member's own.
class InboxController < ApplicationController
  def index
    @inbox = Notification::Inbox.new(Current.member, filter: params[:filter], before: params[:before])
    if turbo_frame_request_id == "inbox_popover"
      @entries = Notification::Inbox.new(Current.member, limit: 24).entries.first(8)
      render :popover, layout: false
    end
  end

  def read
    notification = Current.member.notifications.find(params[:id])
    Notification.mark_read_for!(Current.member, notification.item) if notification.item
    notification.mark_read! unless notification.reload.read?
    redirect_to notification.safe_path, status: :see_other
  end

  def read_all
    Notification.mark_all_read!(Current.member)
    redirect_back_or_to inbox_path, status: :see_other, notice: "Everything is marked read."
  end
end
