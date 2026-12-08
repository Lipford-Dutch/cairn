# A member on a project, with a role: "member" (the team) or "client" (PLAN
# row 17), who sees only the items shown to clients and changes nothing but
# their own comments; Access reads the role. Only a person can be a client.
class Membership < ApplicationRecord
  ROLES = %w[ member client ].freeze

  belongs_to :project
  belongs_to :member

  enum :role, { member: "member", client: "client" }, default: "member", validate: true

  validates :member_id, uniqueness: { scope: :project_id }
  validate :client_is_a_person

  scope :team, -> { where(role: "member") }

  private
    def client_is_a_person
      errors.add(:role, "client is for people, not agents") if client? && member&.agent?
    end
end
