# A public, read-only link to one card, note or message (v0.4), for someone
# who is not on Cairn. The plaintext token is returned once, when the link is
# made, and never stored: only its SHA-256 digest is, and a token is looked up
# by digest and compared in constant time. A link stops working when revoked,
# when it expires, when its item is a draft, archived or in the trash, when
# its card's board or its project is archived, or when the person who made it
# is removed.
class ShareLink < ApplicationRecord
  PREFIX = "cairnshare_".freeze
  SHAREABLE_TYPES = %w[ Card Note Message ].freeze
  EXPIRIES = { "1 day" => 1.day, "7 days" => 7.days, "30 days" => 30.days, "Never" => nil }.freeze

  belongs_to :project
  belongs_to :shareable, polymorphic: true
  include TrashGuarded
  trash_guarded :shareable, on: %i[ create ] # it can still be revoked
  belongs_to :created_by, class_name: "Member"

  validates :shareable_type, inclusion: { in: SHAREABLE_TYPES }
  validates :digest, presence: true, uniqueness: true
  validate :project_matches_shareable

  scope :active, -> { where(revoked_at: nil).where("share_links.expires_at IS NULL OR share_links.expires_at > ?", Time.current) }
  scope :newest_first, -> { order(id: :desc) }

  # Makes a link to shareable for whoever holds it, expiring after expires_in
  # (nil for never). Only a team member who may change the item shares it,
  # and never a draft. Returns [ link, plaintext token ].
  def self.issue!(shareable:, by:, expires_in: nil)
    raise NotAllowed, "that cannot be shared" unless SHAREABLE_TYPES.include?(shareable.class.name)
    Access.new(by).change!(shareable)
    raise NotAllowed, "a draft cannot be shared" if shareable.respond_to?(:draft?) && shareable.draft?
    raise NotAllowed, "only people share links" unless by.person?

    token = PREFIX + SecureRandom.base58(40)
    link = create!(project: shareable.project, shareable: shareable, created_by: by, digest: digest_of(token),
      expires_at: expires_in && Time.current + expires_in)
    [ link, token ]
  end

  # The link a plaintext token opens, or nil when there is none that still
  # works.
  def self.find_by_token(token)
    return if token.blank? || !token.to_s.start_with?(PREFIX) || token.to_s.length > 100

    digest = digest_of(token)
    link = active.includes(:project).find_by(digest: digest)
    return unless link && ActiveSupport::SecurityUtils.secure_compare(link.digest, digest)

    link if link.open?
  end

  # The links that still open their item, newest first, from scope (every
  # link, or one project's): what is public right now.
  def self.live(scope = all)
    scope.active.newest_first.includes(:project, :shareable, :created_by).select(&:open?)
  end

  def self.digest_of(token)
    OpenSSL::Digest::SHA256.hexdigest(token.to_s)
  end

  # Does it still show its item? Not revoked, not expired, its maker still
  # in Cairn, the item there, published, not archived or in the trash, and its
  # board (for a card) and project not archived.
  def open?
    item = shareable
    !revoked? && !expired? && created_by.present? && created_by.active? && item.present? && !project.archived? && item.project.id == project_id &&
      !(item.respond_to?(:draft?) && item.draft?) && !(item.respond_to?(:archived?) && item.archived?) &&
      !(item.respond_to?(:trashed?) && item.trashed?) && !item.try(:board)&.archived?
  end

  def revoked?
    revoked_at.present?
  end

  def expired?
    expires_at.present? && expires_at <= Time.current
  end

  def revoke!(by:)
    raise NotAllowed, "you cannot revoke that link" unless Access.new(by).revoke_share?(self)

    update!(revoked_at: Time.current) unless revoked?
  end

  private
    def project_matches_shareable
      errors.add(:project, "must be the item's project") if shareable && project_id && shareable.project.id != project_id
    end
end
