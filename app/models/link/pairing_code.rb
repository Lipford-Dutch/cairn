# A one-use code the owner mints so another app can pair with this install
# (SPEC §5): ldpair_ + base58, valid for ten minutes, kept as a SHA-256
# digest. It carries what the owner chose when minting it: the scopes the
# peer gets, whether the peer may use private addresses, and which templates
# it may start projects from. Five failed pairing attempts against a code void it.
class Link::PairingCode < ApplicationRecord
  TTL = 10.minutes
  MAX_FAILURES = 5

  belongs_to :created_by, class_name: "Member"

  serialize :scopes, coder: JSON, type: Array
  serialize :allowed_template_ids, coder: JSON, type: Array

  scope :usable, -> { where(used_at: nil, voided_at: nil).where(expires_at: Time.current..).where(failed_attempts: ...MAX_FAILURES) }
  scope :newest_first, -> { order(id: :desc) }

  # Mints a code. Returns [ code, plaintext ]; the plaintext is shown once.
  def self.mint!(by:, scopes:, allow_private: false, template_ids: [])
    raise NotAllowed, "only the owner of Cairn connects apps" unless by&.owner? && by.active?

    plaintext = Link::Credentials.new_code
    code = create!(created_by: by, code_digest: Link::Credentials.digest(plaintext), expires_at: TTL.from_now,
      scopes: Array(scopes).map(&:to_s) & Link::SCOPES, allow_private: ActiveModel::Type::Boolean.new.cast(allow_private) || false,
      allowed_template_ids: Project.templates.where(id: Array(template_ids).compact_blank).pluck(:id))
    [ code, plaintext ]
  end

  # The usable code for plaintext, or nil. Unknown, expired, used and voided
  # codes look the same.
  def self.find_usable(plaintext)
    usable.find_by(code_digest: Link::Credentials.digest(plaintext)) if plaintext.is_a?(String)
  end

  # Spends the code, once, in a single conditional update. True when this call spent it.
  def consume!
    self.class.usable.where(id: id).update_all(used_at: Time.current, updated_at: Time.current) == 1
  end

  def record_failure!
    self.class.where(id: id).update_all([ "failed_attempts = failed_attempts + 1, updated_at = ?", Time.current ])
  end

  def void!
    update!(voided_at: Time.current)
  end
end
