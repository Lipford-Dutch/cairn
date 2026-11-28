# A new comment is recorded on its item with the start of its text. Comments
# on a draft are not recorded: only the draft's author can see them.
module Comment::Activity
  extend ActiveSupport::Concern

  included do
    after_create :record_comment, unless: :draft?
  end

  private
    def record_comment
      Event.record(:commented, item: commentable, by: author, detail: body&.to_plain_text)
    end
end
