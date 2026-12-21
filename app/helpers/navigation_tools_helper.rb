# The header's tools and the phone's bottom bar (v0.2): the command palette,
# bookmarks, the inbox and the scratchpad.
module NavigationToolsHelper
  # The record a show page is about, for the header's bookmark ribbon: the
  # most specific of the ones the page set, when it can be bookmarked and
  # the member can see it. Nil on any other page.
  def page_bookmarkable
    return unless action_name == "show"

    record = [ @card, @todo, @message, @note, @project_file, @project_link, @folder, @board, @todo_list, @project ].compact.first
    record if record.is_a?(ActiveRecord::Base) && record.persisted? && Bookmark.bookmarkable?(record) && access.see?(record)
  end

  def bookmark_button_id(record)
    "bookmark_button_#{record.class.name.underscore}_#{record.id}"
  end

  # The signed-in member's unread count, worked out once per request.
  def unread_inbox_count
    return @unread_inbox_count if defined?(@unread_inbox_count)

    @unread_inbox_count = Notification.unread_count(Current.member, access: access)
  end

  def inbox_count_text(count)
    count >= Notification::COUNT_LIMIT ? "99+" : count.to_s
  end

  def inbox_filter_name(filter)
    { "all" => "All", "mentions" => "Mentions", "agents" => "Agents" }.fetch(filter)
  end

  def notification_kind_name(notification)
    { "assigned" => "Assigned", "mentioned" => "Mention", "posted" => "New message",
      "commented" => "Comment", "work" => "Agent work", "check_in" => "Check-in" }
      .fetch(notification.kind, notification.kind.humanize)
  end
end
