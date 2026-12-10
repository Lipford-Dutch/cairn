# A message or note is recorded when it is published, never while a draft,
# so the feed shows nothing a draft's author alone may see.
module Writing::Activity
  extend ActiveSupport::Concern

  included do
    has_many :events, as: :eventable, dependent: :delete_all
    prepend Recording
    after_save :record_publishing, if: -> { saved_change_to_published_at? && published_at.present? }
  end

  # An edit to what is already published is on the pull feed (Event::FEED_ONLY).
  module Recording
    def revise(by:, **attributes)
      was_published = published_at.present?
      transaction do
        super.tap { |saved| Event.record(:updated, item: self, by: by) if saved && was_published && (attributes.keys & %i[ title body ]).any? }
      end
    end
  end

  private
    def record_publishing
      Event.record(:published, item: self, by: edited_by || author)
    end
end
