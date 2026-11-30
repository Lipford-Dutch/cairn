# Sending one push message to a subscription. The web-push gem encrypts the
# message for the browser's keys and signs the request with this install's
# VAPID keys (Cairn::Vapid); the request itself is sent here, so the endpoint's
# answer decides what happens: 2xx is sent, 404 or 410 removes the
# subscription, 429 or 5xx raises Unavailable so the job tries again later,
# and anything else is logged and dropped.
module PushSubscription::Delivery
  extend ActiveSupport::Concern

  class Unavailable < StandardError; end

  TIMEOUT = 10

  # Returns :sent, :gone (and the subscription is destroyed) or :refused.
  def deliver(payload)
    request = WebPush::Request.new(message: payload, vapid: Cairn::Vapid.details, ttl: 1.day.to_i, urgency: "normal",
      subscription: { endpoint: endpoint, keys: { p256dh: p256dh, auth: auth } })
    response = post(request)

    case response.code.to_i
    when 200..299
      update_column(:last_sent_at, Time.current)
      :sent
    when 404, 410
      destroy
      :gone
    when 429, 500..599
      raise Unavailable, "#{URI(endpoint).host} answered #{response.code}"
    else
      Rails.logger.warn("push to #{URI(endpoint).host} refused: #{response.code} #{response.body.to_s.truncate(200)}")
      :refused
    end
  end

  private
    def post(request)
      uri = URI(endpoint)
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = uri.scheme == "https"
      http.open_timeout = http.read_timeout = TIMEOUT
      http.post(uri.request_uri, request.body, request.headers)
    end
end
