# A project a member keeps at the top of their projects list.
class Pin < ApplicationRecord
  belongs_to :member
  belongs_to :project

  validates :project_id, uniqueness: { scope: :member_id }
end
