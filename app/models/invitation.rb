# A link the owner makes to bring someone in. Single use, expires after
# LIFETIME, and can be revoked until it is used. There is no other way to join.
class Invitation < ApplicationRecord
  LIFETIME = 7.days

  # Raised when a link is used after it was used, revoked or expired.
  class Unusable < StandardError; end

  belongs_to :created_by, class_name: "Member"
  belongs_to :used_by, class_name: "Member", optional: true
  belongs_to :project, optional: true

  has_secure_token :token, length: 32

  validates :role, inclusion: { in: Membership::ROLES }

  before_validation(on: :create) do
    self.expires_at ||= LIFETIME.from_now
    self.role = role.presence || "member"
  end

  scope :newest_first, -> { order(created_at: :desc, id: :desc) }

  def self.issue!(by:, project: nil, role: "member")
    raise NotAllowed, "only the owner can invite people" unless by.owner? && by.active? && !by.read_only?
    create!(created_by: by, project: project, role: role.to_s.presence || "member")
  end

  # :open, :used, :revoked or :expired.
  def status
    if used_at then :used
    elsif revoked_at then :revoked
    elsif expires_at <= Time.current then :expired
    else :open
    end
  end

  def usable?
    status == :open
  end

  def revoke!(by:)
    raise NotAllowed, "only the owner can revoke invitations" unless by.owner? && by.active? && !by.read_only?
    update!(revoked_at: Time.current) if usable?
  end

  # Joins as a new person. Returns the member, unsaved with errors when the
  # details are invalid. Raises Unusable when the link no longer works; the row
  # lock makes two people racing for one link get one member between them.
  def accept!(name:, email_address:, password:, password_confirmation:)
    transaction do
      lock!
      raise Unusable unless usable?

      member = Member.new(name: name, email_address: email_address,
        password: password, password_confirmation: password_confirmation)
      if member.save
        update!(used_at: Time.current, used_by: member)
        project.memberships.create!(member: member, role: role) if project.present?
      end
      member
    end
  end
end
