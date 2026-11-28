# A member assigned to a card. Who may be assigned is checked by Card#revise.
class CardAssignment < ApplicationRecord
  belongs_to :card
  belongs_to :member

  validates :member_id, uniqueness: { scope: :card_id }
end
