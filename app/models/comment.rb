# A comment on a card, a to-do, a message or a note, with formatted text that
# can carry files and @mentions. Anyone who can see the item can read it (so a
# comment on a draft is as private as the draft); its author alone edits or
# deletes it, while the item still takes comments.
class Comment < ApplicationRecord
  # The most characters a comment may hold.
  MAX_LENGTH = 10_000

  include FormattedText
  include Comment::Activity
  include Searchable
  include Reactable

  belongs_to :commentable, polymorphic: true
  include TrashGuarded
  trash_guarded :commentable
  belongs_to :author, class_name: "Member"
  has_formatted_text :body, max: MAX_LENGTH

  delegate :project, to: :commentable

  validate :body_present

  def draft?
    commentable.respond_to?(:draft?) && commentable.draft?
  end

  def revise(by:, body:)
    check_change!(by)
    before = self.body&.body&.to_html
    self.body = body
    self.edited_by = by
    self.edited_at = Time.current if self.body.body&.to_html != before
    save.tap do |saved|
      if saved
        update_comment_activity unless draft?
        commentable.announce_comments
      end
    end
  end

  def remove(by:)
    check_change!(by)
    transaction do
      clear_comment_activity unless draft?
      destroy!
    end
    commentable.announce_comments
  end

  def edited?
    edited_at.present?
  end

  private
    def check_change!(by)
      raise NotAllowed, "you cannot comment on an item in the trash" if commentable.try(:trashed?)

      commentable.check_commenting!(by)
      Access.new(by).change!(self)
    end

    def body_present
      errors.add(:body, "can't be blank") if body.blank?
    end
end
