# A member given a to-do. Kept apart from cards' assignees (M3); M7 reads both
# for "my assignments".
class Todo::Assignment < ApplicationRecord
  belongs_to :todo, touch: true
  belongs_to :member

  validates :member_id, uniqueness: { scope: :todo_id }
end
