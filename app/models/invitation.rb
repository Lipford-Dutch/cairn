# A link the owner makes to bring someone in. Single use, expires after
# LIFETIME, and can be revoked until it is used. There is no other way to join.
class Invitation < ApplicationRecord
  LIFETIME = 7.days

  # Raised when a link is used after it was used, revoked or expired.
  class Unusable < StandardError; end
  # Raised when a client invitation's project is gone: joining would make a
  # team account, which a client was never meant to have.
  class ProjectGone < Unusable; end

  belongs_to :created_by, class_name: "Member"
  belongs_to :used_by, class_name: "Member", optional: true
  belongs_to :project, optional: true

  has_secure_token :token, length: 32

  normalizes :email_address, with: ->(email) { email.strip.downcase.presence }

  validates :role, inclusion: { in: Membership::ROLES }
  validates :email_address, format: { with: URI::MailTo::EMAIL_REGEXP }, length: { maximum: 255 }, allow_nil: true
  validate :email_is_free, on: :create
  validate :client_names_a_project, on: :create

  before_validation(on: :create) do
    self.expires_at ||= LIFETIME.from_now
    self.role = role.presence || "member"
  end

  scope :newest_first, -> { order(created_at: :desc, id: :desc) }

  # email_address, when given, is the only address the invitee can join with.
  def self.issue!(by:, project: nil, role: "member", email_address: nil)
    raise NotAllowed, "only the owner can invite people" unless by.owner? && by.active? && !by.read_only?
    create!(created_by: by, project: project, role: role.to_s.presence || "member", email_address: email_address)
  end

  # :open, :used, :revoked, :project_gone or :expired.
  def status
    if used_at then :used
    elsif revoked_at then :revoked
    elsif project_gone? then :project_gone
    elsif expires_at <= Time.current then :expired
    else :open
    end
  end

  def usable?
    status == :open
  end

  # A client invitation whose project was deleted, or one made before a
  # client invitation had to name a project.
  def project_gone?
    role == "client" && project.nil?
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
      raise ProjectGone if status == :project_gone
      raise Unusable unless usable?

      # An invitation made for one address joins with that address only.
      member = Member.new(name: name, email_address: self.email_address || email_address,
        password: password, password_confirmation: password_confirmation)
      if member.save
        update!(used_at: Time.current, used_by: member)
        project.memberships.create!(member: member, role: role) if project.present?
      else
        point_to_restore(member)
      end
      member
    end
  end

  private
    # A client must name a project: with none, Cairn would treat them as team.
    def client_names_a_project
      errors.add(:base, "Choose a project for a client invitation") if role == "client" && project.nil?
    end

    def email_is_free
      return if email_address.nil?

      if Member.where.not(removed_at: nil).exists?(email_address: email_address)
        errors.add(:email_address, "belongs to a removed person; restore them instead")
      elsif Member.exists?(email_address: email_address)
        errors.add(:email_address, "is already used by someone in Cairn")
      end
    end

    # A removed person's email is still theirs; the owner can restore them.
    def point_to_restore(member)
      return unless member.errors.of_kind?(:email_address, :taken) && Member.where.not(removed_at: nil).exists?(email_address: member.email_address)

      member.errors.delete(:email_address, :taken)
      member.errors.add(:base, "That email belongs to an account that was removed. Ask the owner to restore your account.")
    end
end
