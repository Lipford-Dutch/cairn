# One paired app (SPEC §5, §6): the peer as it described itself at pairing,
# what each side granted the other, and the per-direction credentials. Cairn
# issued the incoming ones (the token the peer presents, kept as a digest,
# and the secret the peer signs pushed events with, kept encrypted); the peer
# issued the outgoing ones (both kept encrypted). A connection is active,
# paused (by the owner, by a restore, or after failed deliveries; credentials
# are kept) or revoked, which is for good.
#
# A connection is its own kind of principal: it is not a member, its token is
# never an agent's or a person's, and it can never start an agent.
class Link::Connection < ApplicationRecord
  STATUSES = %w[ active paused revoked ].freeze
  PAUSE_REASONS = %w[ restore owner delivery_failures ].freeze
  REVOKE_REASONS = %w[ owner peer_revoked ].freeze

  belongs_to :created_by, class_name: "Member"
  has_many :events, class_name: "Link::Event", foreign_key: :link_connection_id, dependent: :delete_all, inverse_of: :connection
  has_many :received_events, class_name: "Link::ReceivedEvent", foreign_key: :link_connection_id, dependent: :delete_all
  has_many :idempotency_keys, class_name: "Link::IdempotencyKey", foreign_key: :link_connection_id, dependent: :delete_all
  has_many :external_links, class_name: "Link::ExternalLink", foreign_key: :link_connection_id, dependent: :delete_all, inverse_of: :connection
  has_many :sent_events, class_name: "Event", foreign_key: :link_connection_id, dependent: :nullify

  serialize :scopes_granted_to_peer, coder: JSON, type: Array
  serialize :scopes_granted_by_peer, coder: JSON, type: Array
  serialize :allowed_template_ids, coder: JSON, type: Array

  validates :status, inclusion: { in: STATUSES }
  validates :role, inclusion: { in: %w[ issuer initiator ] }

  scope :not_revoked, -> { where.not(status: "revoked") }
  scope :active, -> { where(status: "active") }
  scope :newest_first, -> { order(id: :desc) }

  before_validation { self.public_id ||= "conn_" + SecureRandom.alphanumeric(26) }

  # The connection a presented bearer token belongs to, or nil.
  def self.authenticate(token)
    return unless token.is_a?(String) && Link::Credentials::TOKEN.match?(token)

    find_by(incoming_token_digest: Link::Credentials.digest(token))
  end

  # Restoring a backup pauses every active connection before the app serves a
  # request (SPEC §6.3), so a restored copy never acts as the live install.
  # One already paused (by the owner, or after failed deliveries) keeps its
  # reason, so resuming what the restore paused never resumes it.
  def self.pause_all_for_restore!(now: Time.current)
    active.update_all(status: "paused", status_reason: "restore", paused_at: now, updated_at: now)
  end

  %w[ active paused revoked ].each do |state|
    define_method(:"#{state}?") { status == state }
  end

  def incoming_signing_secret
    Link::Credentials.decrypt(incoming_signing_secret_ciphertext)
  end

  def outgoing_token
    Link::Credentials.decrypt(outgoing_token_ciphertext)
  end

  def outgoing_signing_secret
    Link::Credentials.decrypt(outgoing_signing_secret_ciphertext)
  end

  # Are some of its stored credentials no longer readable here? They are
  # encrypted with a key from SECRET_KEY_BASE, so after a move to a machine
  # with another secret nothing is pushed and no pushed event checks out.
  def credentials_unreadable?
    return false if revoked?

    [ incoming_signing_secret_ciphertext, outgoing_token_ciphertext, outgoing_signing_secret_ciphertext ]
      .compact_blank.any? { |ciphertext| Link::Credentials.decrypt(ciphertext).nil? }
  end

  # Why it is paused or revoked, in words for the owner.
  def status_words
    reason = { "restore" => "by a restore", "owner" => "by you", "delivery_failures" => "after failed deliveries",
      "peer_revoked" => "by #{name}" }[status_reason]
    [ status.capitalize, reason ].compact.join(" ")
  end

  def granted_to_peer?(scope)
    scopes_granted_to_peer.include?(scope.to_s)
  end

  def granted_by_peer?(scope)
    scopes_granted_by_peer.include?(scope.to_s)
  end

  # Where server-to-server calls go: the peer's server_origin when it gave one.
  def server_base
    peer_server_origin.presence || peer_origin
  end

  def client
    Link::Client.new(server_base, allow_private: allow_private, token: outgoing_token)
  end

  # Is the peer one Cairn pushes events to: reachable, and it granted
  # events:write? Then events wait in the outbox while the connection is paused.
  def push_target?
    !revoked? && peer_receives_push && granted_by_peer?("events:write")
  end

  # Does Cairn push events to the peer right now?
  def pushes?
    active? && push_target? && outgoing_token.present? && outgoing_signing_secret.present?
  end

  def name
    peer_app.to_s.titleize
  end

  # The responder's view of the connection (connection.schema.json).
  def document
    {
      protocol: Link::PROTOCOL, id: public_id, status: status, status_reason: status_reason,
      local: { app: Link::APP, version: Cairn::VERSION, instance_id: Link::Identity.instance_id },
      peer: { app: peer_app, version: peer_version, instance_id: peer_instance_id, origin: peer_origin,
              server_origin: peer_server_origin.presence, receives_push: peer_receives_push }.compact,
      scopes: { granted_to_peer: scopes_granted_to_peer, granted_by_peer: scopes_granted_by_peer },
      created_at: created_at.utc.iso8601, updated_at: updated_at.utc.iso8601,
      paused_at: (paused_at.utc.iso8601 if paused? && paused_at),
      revoked_at: (revoked_at.utc.iso8601 if revoked? && revoked_at)
    }.compact.merge(status_reason: (status_reason unless active?))
  end

  # The owner changes what the other app may do here, and which templates it
  # may start projects from, after pairing. The other app reads the new
  # scopes from GET /connection; nothing else changes.
  def revise!(by:, scopes:, template_ids:)
    check_owner!(by)
    raise NotAllowed, "a disconnected app cannot be changed" if revoked?

    update!(scopes_granted_to_peer: Array(scopes).map(&:to_s) & Link::SCOPES,
      allowed_template_ids: Project.templates.where(id: Array(template_ids).compact_blank).pluck(:id))
  end

  # The owner pauses: nothing is sent or accepted until resumed.
  def pause!(by:, reason: "owner")
    check_owner!(by)
    raise NotAllowed, "a disconnected app cannot be paused" if revoked?

    update!(status: "paused", status_reason: reason, paused_at: Time.current)
  end

  # The owner resumes a paused connection once the peer confirms it still
  # knows this one, with the instance it paired with (SPEC §6.2). Returns nil,
  # or a sentence saying why not.
  def resume!(by:)
    check_owner!(by)
    return "Only a paused connection can be resumed." unless paused?

    answer = client.get("#{Link::BASE_PATH}/connection")
    document = answer.json if answer.success?
    return "#{name} did not confirm the connection (#{answer.error_code || answer.status})." unless document.is_a?(Hash)
    return "#{name} reports a different install than the one paired with." unless document.dig("local", "instance_id") == peer_instance_id
    return "#{name} reports the connection as #{document["status"]}." unless document["status"].in?(%w[ active paused ])

    update!(status: "active", status_reason: nil, paused_at: nil, dead_deliveries: 0, last_error: nil)
    Link::DeliverEventJob.resume_outbox(self)
    nil
  rescue Link::Client::Failed => error
    "#{name} could not be reached: #{error.message}"
  end

  # Disconnect (SPEC §6.2): revoked here at once, then the peer is told with
  # DELETE /connection in the background (Link::DisconnectJob), after which
  # the remaining credentials are destroyed.
  def disconnect!(by:)
    check_owner!(by)
    return if revoked?

    revoke!(reason: "owner", keep_outgoing_token: true)
    Link::DisconnectJob.perform_later(self)
  end

  # Forget locally: revoked on this side only, without calling the peer. The
  # right thing on a restored copy, where calling DELETE would cut off the live install.
  def forget_locally!(by:)
    check_owner!(by)
    revoke!(reason: "owner")
  end

  # Takes a revoked connection off the Connected apps screen for good.
  def remove!(by:)
    check_owner!(by)
    raise NotAllowed, "disconnect the app first" unless revoked?

    destroy!
  end

  def revoke!(reason:, keep_outgoing_token: false)
    update!(status: "revoked", status_reason: reason, revoked_at: Time.current, paused_at: nil,
      incoming_signing_secret_ciphertext: nil, outgoing_signing_secret_ciphertext: nil,
      outgoing_token_ciphertext: (outgoing_token_ciphertext if keep_outgoing_token))
  end

  def forget_outgoing_token!
    update_columns(outgoing_token_ciphertext: nil, updated_at: Time.current)
  end

  private
    def check_owner!(by)
      raise NotAllowed, "only the owner of Cairn manages connected apps" unless by&.owner? && by.active?
    end
end
