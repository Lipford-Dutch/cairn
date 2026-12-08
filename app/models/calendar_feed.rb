# A secret tokenized subscription feed (.ics) for a member's calendar, either
# across all their projects (project_id: nil) or for one specific project.
# Follows the same SHA-256 digest + constant-time comparison pattern as AgentToken:
# the plaintext token is returned once on creation and never stored in the database.
class CalendarFeed < ApplicationRecord
  PREFIX = "cairncal_".freeze

  belongs_to :member
  belongs_to :project, optional: true

  scope :active, -> { where(revoked_at: nil) }

  # Issues a new feed token for this member (and optional project), revoking any
  # previous active feed for the same scope. Returns [ feed, plaintext_token ].
  def self.issue!(member:, project: nil)
    raise NotAllowed, "you cannot subscribe to a calendar feed" unless member&.active?
    Access.new(member).see!(project) if project

    token = PREFIX + SecureRandom.base58(43)
    feed = transaction do
      active.where(member: member, project_id: project&.id).update_all(revoked_at: Time.current)
      create!(member: member, project: project, digest: digest_of(token))
    end
    [ feed, token ]
  end

  # Authenticates a plaintext feed token. Returns the active CalendarFeed or nil
  # if unknown, revoked, the member is removed, or the member lost project access.
  def self.authenticate(token)
    return if token.blank?

    digest = digest_of(token)
    found = active.includes(:member, :project).find_by(digest: digest)
    return unless found && ActiveSupport::SecurityUtils.secure_compare(found.digest, digest)
    return unless found.member.active?
    return if found.project_id.present? && !Access.new(found.member).see?(found.project)

    found
  end

  def self.digest_of(token)
    OpenSSL::Digest::SHA256.hexdigest(token.to_s)
  end

  def revoked?
    revoked_at.present?
  end

  def revoke!(by:)
    raise NotAllowed, "you cannot revoke this calendar feed" unless by&.active? && (by.id == member_id || by.owner?)

    update!(revoked_at: Time.current) unless revoked?
  end

  def to_ics(host: nil)
    Calendar::Ics.new(self, host: host).render
  end
end
