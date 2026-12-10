# One recorded attempt to deliver an outbound webhook event. Keeps the status
# code, any error and bounded response snippet, attempt number, stable
# delivery_id across retries, and payload JSON so failed deliveries can be
# replayed from the UI.
class WebhookDelivery < ApplicationRecord
  MAX_PER_WEBHOOK = 100
  MAX_SNIPPET_BYTES = 4.kilobytes

  belongs_to :webhook

  delegate :project, to: :webhook

  validates :event, presence: true
  validates :delivery_id, presence: true
  validates :attempt, numericality: { only_integer: true, greater_than_or_equal_to: 1 }
  validates :delivered_at, presence: true

  scope :recent, -> { order(delivered_at: :desc, id: :desc) }

  def succeeded?
    error.blank? && status_code.to_i.between?(200, 299)
  end

  def failed?
    !succeeded?
  end

  # Re-enqueues this delivery with a fresh delivery_id.
  def replay!(by:)
    Access.new(by).change!(project)
    payload = parsed_payload
    DeliverWebhookJob.perform_later(webhook, event, payload, delivery_id: SecureRandom.uuid)
  end

  def parsed_payload
    JSON.parse(payload_json.presence || "{}")
  rescue JSON::ParserError
    { "event" => event }
  end
end
