# Messages, notes, cards, and comments can receive lightweight reactions.
module Reactable
  extend ActiveSupport::Concern

  Group = Data.define(:emoji, :count, :reacted, :member_names)

  included do
    has_many :reactions, as: :reactable, dependent: :destroy
  end

  # Grouped reactions in canonical allow-list order. Uses loaded reactions when
  # already preloaded so lists of comments do not run N+1 queries.
  def reaction_groups(for_member: nil)
    list = reactions.loaded? ? reactions.to_a : reactions.includes(:member).to_a
    by_emoji = list.group_by(&:emoji)

    Reaction::EMOJIS.filter_map do |emoji|
      entries = by_emoji[emoji]
      next if entries.blank?

      Group.new(
        emoji: emoji,
        count: entries.size,
        reacted: for_member.present? && entries.any? { |r| r.member_id == for_member.id },
        member_names: entries.map { |r| r.member&.display_name }.compact
      )
    end
  end
end
