# Marks the signed-in member's unread notifications about an item read when
# they open its show page. Included once in ProjectScoped so every item
# controller (cards, to-dos, messages, notes, events, check-ins, files and
# links) clears them in one place.
module ReadsNotifications
  extend ActiveSupport::Concern

  private
    def render(...)
      mark_opened_item_notifications_read if action_name == "show" && Current.member && !@opened_item_notifications_read
      super
    end

    def mark_opened_item_notifications_read
      @opened_item_notifications_read = true
      item = [ @card, @todo, @message, @note, @calendar_event, @check_in, @project_file, @project_link ].compact.first
      return unless item.is_a?(ActiveRecord::Base) && item.persisted?

      Notification.mark_read_for!(Current.member, item)
    end
end
