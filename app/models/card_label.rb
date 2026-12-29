# Attaches a project Label to a Card in the same project.
class CardLabel < ApplicationRecord
  belongs_to :card
  include TrashGuarded
  trash_guarded :card
  belongs_to :label

  delegate :project, to: :card

  validates :label_id, uniqueness: { scope: :card_id }
  validate :label_belongs_to_card_project

  private
    def label_belongs_to_card_project
      return unless card && label

      errors.add(:label, "must belong to the same project as the card") if label.project_id != card.project.id
    end
end
