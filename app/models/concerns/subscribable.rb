# Cards, to-dos, messages, and notes support per-item subscribe/mute toggles.
module Subscribable
  extend ActiveSupport::Concern

  included do
    has_many :subscriptions, as: :subscribable, dependent: :destroy
  end

  def subscription_for(member)
    return nil unless member

    if subscriptions.loaded?
      subscriptions.find { |sub| sub.member_id == member.id }
    else
      subscriptions.find_by(member_id: member.id)
    end
  end

  def subscribed_by?(member)
    return false unless member&.person?

    sub = subscription_for(member)
    return sub.subscribed? if sub

    default_subscribed_by?(member)
  end

  def default_subscribed_by?(member)
    return false unless member&.person?

    return true if respond_to?(:author_id) && author_id == member.id
    return true if respond_to?(:created_by_id) && created_by_id == member.id
    return true if respond_to?(:assignees) && assignees.any? { |assignee| assignee.id == member.id }
    return true if is_a?(Card) && steps.where(completed_at: nil, assignee_id: member.id).exists?
    return true if respond_to?(:comments) && comments.where(author_id: member.id).exists?
    return true if is_a?(Message) && Notification.where(member_id: member.id, subject: self, kind: "posted").exists?

    false
  end
end
