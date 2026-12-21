# An outbound webhook (v0.4): a project tells another app (techat, datum, onq,
# or anything that takes JSON) what happened in it. Each delivery is a POST of
# JSON signed with the webhook's secret:
#
#   X-Cairn-Event: card.moved
#   X-Cairn-Signature-256: sha256=<HMAC-SHA256 of the body with the secret>
#
# The secret is made by Cairn, shown to the team once when made or rotated,
# and kept to sign with. Deliveries go out in the background
# (DeliverWebhookJob), only to http or https addresses that are not on a
# private, loopback or link-local network (Webhook::Address).
class Webhook < ApplicationRecord
  EVENTS = %w[ card.created card.moved todo.completed message.published
    work_request.finished work_request.failed vote.completed ].freeze
  # The activity events (Event#action on an item) each webhook event is made from.
  FROM_ACTIVITY = { [ "Card", "created" ] => "card.created", [ "Card", "moved" ] => "card.moved",
    [ "Todo", "completed" ] => "todo.completed", [ "Message", "published" ] => "message.published" }.freeze
  FROM_WORK = { "work_finished" => "work_request.finished", "work_failed" => "work_request.failed" }.freeze

  belongs_to :project
  belongs_to :created_by, class_name: "Member"
  has_many :deliveries, class_name: "WebhookDelivery", dependent: :destroy

  serialize :events, coder: JSON, type: Array

  normalizes :url, with: ->(url) { url.to_s.strip }

  validates :url, presence: true, length: { maximum: 2000 }
  validate :url_is_public_http
  validate :events_are_known

  scope :active, -> { where(active: true) }
  scope :paused_by_restore, -> { where(active: false).where.not(paused_by_restore_at: nil) }

  # Switching it back on, by anyone, ends a pause a restore made.
  before_save { self.paused_by_restore_at = nil if active? }

  # Adds a webhook to project. Returns [ webhook, secret ]; the webhook is
  # unsaved with errors (and the secret nil) when invalid.
  def self.add(project:, by:, url:, events:)
    Access.new(by).change!(project)
    secret = new_secret
    webhook = project.webhooks.new(created_by: by, url: url, events: Array(events).compact_blank.uniq, secret: secret)
    webhook.save ? [ webhook, secret ] : [ webhook, nil ]
  end

  def self.new_secret
    "whsec_" + SecureRandom.hex(32)
  end

  # Queues a delivery of name, with data, to every active webhook on project
  # that asked for it.
  def self.dispatch(project, name, data)
    return unless EVENTS.include?(name)

    project.webhooks.active.each do |webhook|
      next unless webhook.events.include?(name)

      DeliverWebhookJob.perform_later(webhook, name, webhook.payload(name, data), delivery_id: SecureRandom.uuid)
    end
  end

  # The webhook event an activity event makes, if any.
  def self.name_for(event)
    FROM_WORK[event.action] || FROM_ACTIVITY[[ event.eventable_type, event.action ]]
  end

  def revise(by:, **attributes)
    Access.new(by).change!(project)
    attributes = attributes.slice(:url, :events, :active)
    attributes[:events] = Array(attributes[:events]).compact_blank.uniq if attributes.key?(:events)
    update(attributes)
  end

  def rotate_secret!(by:)
    Access.new(by).change!(project)
    secret = self.class.new_secret
    update!(secret: secret)
    secret
  end

  def remove(by:)
    Access.new(by).change!(project)
    destroy!
  end

  # Sends a test ping delivery to verify the endpoint and signature.
  def ping!(by:)
    Access.new(by).change!(project)
    data = payload("webhook.ping", ping: true, triggered_by: { id: by.id, name: by.display_name })
    DeliverWebhookJob.perform_later(self, "webhook.ping", data, delivery_id: SecureRandom.uuid)
  end

  def payload(name, data)
    { event: name, sent_at: Time.current.iso8601, project: { id: project.id, name: project.name } }.merge(data)
  end

  def sign(body)
    "sha256=" + OpenSSL::HMAC.hexdigest("SHA256", secret, body)
  end

  def record_delivery(status: nil, error: nil, event: nil, delivery_id: nil, attempt: 1, response_snippet: nil, payload_json: nil)
    now = Time.current
    update_columns(last_status_code: status, last_error: error&.truncate(250), last_delivered_at: now, updated_at: now)
    return if event.blank? || delivery_id.blank?

    deliveries.create!(
      event: event,
      delivery_id: delivery_id,
      status_code: status,
      error: error&.truncate(250),
      response_snippet: response_snippet&.byteslice(0, WebhookDelivery::MAX_SNIPPET_BYTES)&.scrub,
      attempt: attempt,
      payload_json: payload_json,
      delivered_at: now
    )
    excess = deliveries.count - WebhookDelivery::MAX_PER_WEBHOOK
    deliveries.order(:id).limit(excess).delete_all if excess.positive?
  end

  def healthy?
    last_delivered_at.present? && last_error.blank? && last_status_code.to_i.between?(200, 299)
  end

  private
    def url_is_public_http
      return if url.blank?

      problem = Webhook::Address.problem_with(url)
      errors.add(:url, problem) if problem
    end

    def events_are_known
      errors.add(:events, "must name at least one event") if events.blank?
      unknown = Array(events) - EVENTS
      errors.add(:events, "has unknown events: #{unknown.join(", ")}") if unknown.any?
    end
end
