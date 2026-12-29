# One card waiting on another in the same project: card is blocked by blocker,
# and so blocker is blocking card. The only relation between cards; it may not
# point a card at itself or close a loop (A waits on B waits on A).
class CardDependency < ApplicationRecord
  belongs_to :card
  include TrashGuarded
  trash_guarded :card
  belongs_to :blocker, class_name: "Card"

  validate :not_twice
  validate :not_itself, :same_project, :no_loop

  private
    def not_twice
      return unless card_id && blocker_id

      errors.add(:base, "That card already blocks this one") if CardDependency.where(card_id: card_id, blocker_id: blocker_id).where.not(id: id).exists?
    end

    def not_itself
      errors.add(:base, "A card cannot block itself") if card_id && card_id == blocker_id
    end

    def same_project
      return unless card && blocker
      return if card.board.project_id == blocker.board.project_id

      errors.add(:base, "Only a card in the same project can block it")
    end

    # Walks what the blocker waits on, and what that waits on; reaching the
    # card means the new link would close a loop.
    def no_loop
      return unless card_id && blocker_id && card_id != blocker_id

      seen = Set[blocker_id]
      frontier = [ blocker_id ]
      while frontier.any?
        frontier = CardDependency.where(card_id: frontier).pluck(:blocker_id).uniq - seen.to_a
        if frontier.include?(card_id)
          errors.add(:base, "That card already waits on this one, so it cannot block it")
          return
        end
        seen.merge(frontier)
      end
    end
end
