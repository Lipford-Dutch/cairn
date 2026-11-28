# A member on a project. The role is "member" for now; a "client" role can be
# added later (see docs/PLAN.md section 5) without reshaping this table.
class Membership < ApplicationRecord
  belongs_to :project
  belongs_to :member

  enum :role, { member: "member" }, default: "member", validate: true

  validates :member_id, uniqueness: { scope: :project_id }
end
