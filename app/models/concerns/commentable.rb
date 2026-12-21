# Something people discuss: a card, a to-do, a message or a note. Comments
# list oldest first, so the newest is last, and everyone viewing the item sees
# a new, edited or deleted comment without reloading. Deleting the item
# deletes its comments and their files.
module Commentable
  extend ActiveSupport::Concern

  included do
    has_many :comments, -> { order(:created_at, :id) }, as: :commentable, dependent: :destroy, inverse_of: :commentable
  end

  # Adds a comment. Returns it, unsaved with errors when invalid.
  def comment(by:, body:)
    raise NotAllowed, "you cannot comment on an item in the trash" if try(:trashed?)

    check_commenting!(by)
    comment = comments.new(author: by, body: body, edited_by: by)
    comment.save.tap { |saved| announce_comments if saved }
    comment
  end

  # The comments with everything their display needs, in a fixed number of
  # queries however many there are (see Attachables).
  def comments_for_display
    comments.includes({ author: :owned_by }, { reactions: :member }, rich_text_body: { embeds_attachments: :blob }).to_a.tap do |list|
      Attachables.preload(list)
    end
  end

  # May this member comment here? Whoever may change the item, and a client
  # on an item shown to clients (Access#comment_on?), never on a trashed item.
  def commenting_allowed?(access)
    !try(:trashed?) && access.comment_on?(self)
  end

  def check_commenting!(by)
    raise NotAllowed, "you cannot comment on an item in the trash" if try(:trashed?)

    Access.new(by).comment_on?(self) or raise NotAllowed, "you cannot comment on that"
  end

  # The stream a page showing this item's comments listens on.
  def comments_stream
    [ self, :comments ]
  end

  # Tells everyone viewing the item to refresh once the change is saved. The
  # broadcast carries no content; each page fetches itself as its own member.
  def announce_comments
    stream = comments_stream
    ActiveRecord.after_all_transactions_commit do
      Turbo::StreamsChannel.broadcast_refresh_to(*stream)
    end
  end
end
