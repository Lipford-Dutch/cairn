# A member's explicit notification preference for a single item (card, to-do,
# message, or note). subscribed: true opts in to comment notifications even
# without an @mention; subscribed: false mutes comment notifications for the
# item even if the member is its author or assignee.
class Subscription < ApplicationRecord
  SUBSCRIBABLE_TYPES = %w[ Card Todo Message Note CalendarEvent ].freeze

  belongs_to :member
  belongs_to :subscribable, polymorphic: true
  include TrashGuarded
  trash_guarded :subscribable

  validates :subscribable_type, inclusion: { in: SUBSCRIBABLE_TYPES }
  validates :member_id, uniqueness: { scope: %i[ subscribable_type subscribable_id ] }

  def self.toggle(subscribable:, by:, subscribed: nil)
    Access.new(by).see!(subscribable)
    raise NotAllowed, "that is in the trash" if subscribable.try(:trashed?)
    raise NotAllowed, "only people can subscribe or mute items" unless by&.person?

    record = find_or_initialize_by(member: by, subscribable: subscribable)
    next_state = if subscribed.nil?
      !subscribable.subscribed_by?(by)
    else
      ActiveModel::Type::Boolean.new.cast(subscribed)
    end
    record.update!(subscribed: next_state)
    record
  end
end
