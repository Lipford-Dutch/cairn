# Sending one push message to a subscription. The web-push gem encrypts the
# message for the browser's keys and signs the request with this install's
# VAPID keys (Cairn::Vapid); the request itself is sent here, so the endpoint's
# answer decides what happens: 2xx is sent, 404 or 410 removes the
# subscription, 429 or 5xx raises Unavailable so the job tries again later,
# and anything else is logged and dropped. The request goes only to the address
# Webhook::Address checked, so a name cannot lead into a private network.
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
  rescue Webhook::Address::Refused => error
    Rails.logger.warn("push refused: #{error.message}")
    :refused
  end

  private
    # No proxy, which would look the name up again, and no second try.
    def post(request)
      uri = URI(endpoint)
      return post_to(uri, nil, request) if Rails.configuration.x.push_insecure_endpoints

      Webhook::Address.reach(Webhook::Address.resolve!(uri.host)) { |address| post_to(uri, address, request) }
    end

    def post_to(uri, address, request)
      http = Net::HTTP.new(uri.host, uri.port, nil)
      http.ipaddr = address if address
      http.max_retries = 0
      http.use_ssl = uri.scheme == "https"
      http.open_timeout = http.read_timeout = TIMEOUT
      http.post(uri.request_uri, request.body, request.headers)
    end
end
