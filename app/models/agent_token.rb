# The secret an agent acts with: `Authorization: Bearer <token>` on the HTTP
# API and the MCP endpoint. The token is random (256 bits), shown once when
# issued and never stored: only its SHA-256 digest is kept, looked up by that
# digest and compared in constant time. A read-only token can read everything
# its agent can, and change nothing.
class AgentToken < ApplicationRecord
  PREFIX = "cairn_".freeze

  belongs_to :agent, class_name: "Member"

  scope :active, -> { where(revoked_at: nil) }

  # Makes a token for the agent and returns it in plain form, this once.
  def self.issue!(agent, read_only: false)
    token = PREFIX + SecureRandom.base58(43)
    create!(agent: agent, read_only: read_only, digest: digest_of(token))
    token
  end

  # The working token for this secret, or nil: unknown, revoked, or its agent
  # revoked. The agent comes back marked read-only when the token is.
  def self.authenticate(token)
    return if token.blank?

    digest = digest_of(token)
    found = active.includes(:agent).find_by(digest: digest)
    return unless found && ActiveSupport::SecurityUtils.secure_compare(found.digest, digest)
    return unless found.agent.agent? && found.agent.active?

    found.touch_last_used
    found.agent.read_only = found.read_only?
    found
  end

  def self.digest_of(token)
    OpenSSL::Digest::SHA256.hexdigest(token.to_s)
  end

  def revoked?
    revoked_at.present?
  end

  # At most once a minute, so a busy agent does not write on every request.
  def touch_last_used
    update_column(:last_used_at, Time.current) if last_used_at.nil? || last_used_at < 1.minute.ago
  end
end
