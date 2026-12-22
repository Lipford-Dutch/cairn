# The secret a person's connector acts with on /api/connector
# (docs/CONNECTOR-API.md). It belongs to a person and sees work only for
# that person's agents. Like an agent token it is random, shown once and kept
# only as a SHA-256 digest; it lives in its own table, so an agent token is
# never a connector token and the other way round. Each use marks when its
# connector last checked in.
class ConnectorToken < ApplicationRecord
  PREFIX = "cairnc_".freeze
  # A connector polls at least every 25 seconds while it runs.
  CHECKED_IN_WITHIN = 2.minutes
  TOUCH_EVERY = 30.seconds

  belongs_to :member

  normalizes :name, with: ->(name) { name.squish }
  validates :name, presence: true, length: { maximum: 100 }
  validate { errors.add(:member, "must be a person") unless member&.person? }

  scope :active, -> { where(revoked_at: nil) }
  scope :checked_in, -> { active.where(last_used_at: CHECKED_IN_WITHIN.ago..) }
  scope :online, -> { active.where(last_seen_at: CHECKED_IN_WITHIN.ago..) }

  # Makes a token for person (by must be that person) and returns the record
  # and the token in plain form, this once.
  def self.issue!(person, name:, by:)
    raise NotAllowed, "only its person makes a connector token" unless by == person && person.active? && person.person? && !by.read_only?
    raise NotAllowed, "a client account makes no tokens" if Access.new(person).client_only?

    token = PREFIX + SecureRandom.base58(43)
    [ create!(member: person, name: name, digest: AgentToken.digest_of(token)), token ]
  end

  # The working token for this secret, or nil: unknown, revoked, or its
  # person removed.
  def self.authenticate(token)
    return if token.blank?

    digest = AgentToken.digest_of(token)
    found = active.includes(:member).find_by(digest: digest)
    return unless found && ActiveSupport::SecurityUtils.secure_compare(found.digest, digest)
    return unless found.member.person? && found.member.active?

    found.check_in
    found
  end

  # Has a connector of this person's checked in lately?
  def self.checked_in_for?(person)
    person.present? && checked_in.exists?(member: person)
  end

  def revoke!(by:)
    raise NotAllowed, "only its person revokes a connector token" unless by == member && !by.read_only?

    update!(revoked_at: Time.current) unless revoked?
  end

  def revoked?
    revoked_at.present?
  end

  def check_in
    update_column(:last_used_at, Time.current) if last_used_at.nil? || last_used_at < TOUCH_EVERY.ago
  end

  def record_presence!(machine_name: nil)
    attrs = { last_seen_at: Time.current }
    cleaned = machine_name.to_s.squish.first(100).presence
    attrs[:machine_name] = cleaned if cleaned
    update_columns(attrs)
  end

  def online?
    !revoked? && last_seen_at.present? && last_seen_at > CHECKED_IN_WITHIN.ago
  end
end
