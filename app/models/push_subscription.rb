# A browser on one of a member's devices that turned push on (M10): the push
# service's endpoint and the browser's keys. It belongs to the signed-in
# session that turned it on, so signing out, changing the password or being
# removed stops push to it. A push service that answers 404 or 410 has
# dropped the subscription, so it is removed. Cairn posts to the endpoint from
# inside its own network, so one on this machine or a private network is
# refused (Webhook::Address).
class PushSubscription < ApplicationRecord
  include PushSubscription::Delivery

  belongs_to :member
  belongs_to :session, optional: true

  normalizes :device_name, with: ->(name) { name.to_s.squish.truncate(100) }

  validates :endpoint, presence: true, length: { maximum: 2000 }
  validates :p256dh, :auth, presence: true, length: { maximum: 200 }
  validate :endpoint_is_a_push_service
  validate :keys_are_keys

  scope :newest_first, -> { order(created_at: :desc, id: :desc) }

  # Turns push on for the browser of this session, given the browser's
  # PushSubscription (endpoint and keys). The same browser turning it on
  # again, under anyone, replaces its old subscription.
  def self.register(session:, endpoint:, p256dh:, auth:, user_agent: nil)
    member = session.member
    raise NotAllowed, "only people get push notifications" unless member.person? && member.active?

    subscription = find_or_initialize_by(endpoint: endpoint.to_s)
    subscription.update(member: member, session: session, p256dh: p256dh, auth: auth,
      device_name: PushSubscription::DeviceName.from(user_agent))
    subscription
  end

  private
    def endpoint_is_a_push_service
      uri = URI.parse(endpoint.to_s)
      insecure = Rails.configuration.x.push_insecure_endpoints
      allowed = insecure ? %w[ https http ] : %w[ https ]
      return errors.add(:endpoint, "must be an https address") unless allowed.include?(uri.scheme) && uri.host.present?

      problem = Webhook::Address.problem_with(endpoint) unless insecure
      errors.add(:endpoint, problem) if problem
    rescue URI::InvalidURIError
      errors.add(:endpoint, "is not an address")
    end

    # p256dh is an uncompressed P-256 point (65 bytes), auth a 16-byte secret.
    def keys_are_keys
      errors.add(:p256dh, "is not a browser key") unless decoded_size(p256dh) == 65
      errors.add(:auth, "is not a browser secret") unless decoded_size(auth) == 16
    end

    def decoded_size(value)
      Base64.urlsafe_decode64(value.to_s.delete("=") + "=" * (-value.to_s.delete("=").size % 4)).bytesize
    rescue ArgumentError
      nil
    end
end
