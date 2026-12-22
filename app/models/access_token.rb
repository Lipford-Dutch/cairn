# The secret a member acts with on the HTTP API and the MCP endpoint:
# `Authorization: Bearer <token>`. An agent has an agent token (cairn_...,
# see AgentToken); a person makes personal access tokens (cairnp_...), which
# act as that person. A token is random (256 bits), shown once when issued
# and never stored: only its SHA-256 digest is kept, looked up by that digest
# and compared in constant time.
#
# Every token reads what its member can. A person's token may also have:
#   write         add and change things
#   manage        start, archive and staff projects, and delete for good
#   start_agents  start agents working; off unless asked for, because it
#                 runs programs on someone's machine
# An agent's token has write and manage unless it is read-only, and never
# start_agents (an agent starts no one).
class AccessToken < ApplicationRecord
  AGENT_PREFIX = "cairn_".freeze
  PERSONAL_PREFIX = "cairnp_".freeze
  SCOPES = %w[ write manage start_agents ].freeze

  belongs_to :member
  has_many :idempotency_keys, dependent: :delete_all

  normalizes :name, with: ->(name) { name.squish }
  validates :name, length: { maximum: 100 }
  validates :name, presence: true, if: -> { member&.person? && digest_changed? }

  scope :active, -> { where(revoked_at: nil) }
  scope :newest_first, -> { order(id: :desc) }

  class << self
    # Makes a personal token for person (by must be that person, acting from
    # the web, never through another token) and returns the record and the
    # token in plain form, this once.
    def issue_personal!(person, name:, by:, scopes: [])
      unless by == person && person.active? && person.person? && by.access_token.nil?
        raise NotAllowed, "only its person makes a personal access token"
      end
      raise NotAllowed, "a client account makes no tokens" if Access.new(person).client_only?

      token = PERSONAL_PREFIX + SecureRandom.base58(43)
      record = create!(member: person, name: name, scopes: normalize_scopes(scopes), digest: digest_of(token))
      [ record, token ]
    end

    # The working token for this secret, or nil: unknown, revoked, or its
    # member removed. The member comes back knowing which token they act
    # through, so Access refuses what it does not allow.
    def authenticate(token)
      return if token.blank?

      digest = digest_of(token)
      found = active.includes(:member).find_by(digest: digest)
      return unless found && ActiveSupport::SecurityUtils.secure_compare(found.digest, digest)
      return unless found.member.active?
      return unless found.member.person? == token.to_s.start_with?(PERSONAL_PREFIX)

      found.touch_last_used
      found.member.act_through(found)
      found
    end

    def digest_of(token)
      OpenSSL::Digest::SHA256.hexdigest(token.to_s)
    end

    # The scopes among those given, in order, space-separated; manage and
    # start_agents change things, so they bring write along.
    def normalize_scopes(scopes)
      wanted = Array(scopes).map(&:to_s)
      wanted |= [ "write" ] if (wanted & %w[ manage start_agents ]).any?
      (SCOPES & wanted).join(" ")
    end
  end

  def personal?
    member.person?
  end

  def allows?(scope)
    case scope.to_s
    when "read" then true
    when "start_agents" then personal? && scope_list.include?("start_agents")
    else personal? ? scope_list.include?(scope.to_s) : !read_only?
    end
  end

  # Every scope it has, read first.
  def granted_scopes
    [ "read", *SCOPES.select { |scope| allows?(scope) } ]
  end

  # Nothing can be changed through it.
  def reading_only?
    !allows?("write")
  end

  # Stops the token and makes another with the same name and scopes. Returns
  # the new record and its plain form, this once.
  def rotate!(by:)
    check_own!(by)
    raise NotAllowed, "a revoked token cannot be rotated" if revoked?

    transaction do
      revoke!(by: by)
      self.class.issue_personal!(member, name: name, scopes: scope_list, by: by)
    end
  end

  def revoke!(by:)
    check_own!(by)
    update!(revoked_at: Time.current) unless revoked?
  end

  def revoked?
    revoked_at.present?
  end

  # At most once a minute, so a busy token does not write on every request.
  def touch_last_used
    update_column(:last_used_at, Time.current) if last_used_at.nil? || last_used_at < 1.minute.ago
  end

  private
    def scope_list
      scopes.split
    end

    def check_own!(by)
      raise NotAllowed, "only its person changes a personal access token" unless personal? && by == member && by.access_token.nil?
    end
end
