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

  after_save :settle_client_account
  after_destroy :settle_client_account

  private
    # Member#client_account outlasts memberships: set whenever a person is a
    # client somewhere and on no team, and cleared only by a team membership,
    # which for a client account only the install's owner can give
    # (Project::Roster). Leaving every project keeps it set.
    def settle_client_account
      return unless member&.person? && !member.owner?

      memberships = Membership.where(member_id: member_id)
      if memberships.team.exists?
        member.update_column(:client_account, false) if member.client_account?
      elsif memberships.client.exists?
        member.update_column(:client_account, true) unless member.client_account?
      end
    end

    def client_is_a_person
      errors.add(:role, "client is for people, not agents") if client? && member&.agent?
    end
end
