# A new comment is recorded on its item with the start of its text. Comments
# on a draft are not recorded: only the draft's author can see them. Editing
# or deleting the comment keeps the activity entry's text in sync.
module Comment::Activity
  extend ActiveSupport::Concern

  included do
    after_create :record_comment, unless: :draft?
  end

  def update_comment_activity
    return unless (event = comment_activity_event)

    event.update!(detail: ExcerptsHelper.plain_text(body).to_s.squish.truncate(160).presence)
  end

  def clear_comment_activity
    return unless (event = comment_activity_event)

    event.update!(detail: nil)
  end

  private
    def record_comment
      event = Event.record(:commented, item: commentable, by: author, detail: ExcerptsHelper.plain_text(body))
      event.update_column(:comment_id, id)
    end

    def comment_activity_event
      Event.find_by(comment_id: id) ||
        Event.where(eventable: commentable, actor_id: author_id, action: "commented", comment_id: nil)
          .where(created_at: (created_at - 2.seconds)..(created_at + 2.seconds))
          .order(id: :desc).first
    end
end
