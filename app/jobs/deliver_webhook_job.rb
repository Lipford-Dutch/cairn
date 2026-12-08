require "net/http"

# Sends one outbound webhook delivery (v0.4): POSTs the JSON payload, signed
# with the webhook's secret, to the webhook's address, waiting at most five
# seconds. It connects only to an address checked by Webhook::Address, and
# does not follow redirects. The outcome (the status code, or what went wrong)
# is kept on the webhook for the team to see; a failed delivery is not tried
# again.
class DeliverWebhookJob < ApplicationJob
  queue_as :default

  TIMEOUT = 5

  discard_on ActiveJob::DeserializationError

  def perform(webhook, name, payload)
    return unless webhook.active?

    body = payload.to_json
    uri = URI.parse(webhook.url)
    problem = Webhook::Address.problem_with(webhook.url)
    return webhook.record_delivery(error: "Refused: the address #{problem}") if problem

    address = Webhook::Address.resolve!(uri.host)
    response = post(uri, address, body, name, webhook.sign(body))
    code = response.code.to_i
    webhook.record_delivery(status: code, error: (code.between?(200, 299) ? nil : "#{code} #{response.message}".strip))
  rescue Webhook::Address::Refused => error
    webhook.record_delivery(error: "Refused: #{error.message}")
  rescue Net::OpenTimeout, Net::ReadTimeout, Net::WriteTimeout
    webhook.record_delivery(error: "Timed out after #{TIMEOUT} seconds")
  rescue SocketError, SystemCallError, IOError, OpenSSL::SSL::SSLError, URI::InvalidURIError => error
    webhook.record_delivery(error: "#{error.class.name.demodulize}: #{error.message}")
  end

  private
    def post(uri, address, body, name, signature)
      http = Net::HTTP.new(uri.host, uri.port)
      http.ipaddr = address
      http.use_ssl = uri.scheme == "https"
      http.open_timeout = http.read_timeout = http.write_timeout = TIMEOUT
      http.ssl_timeout = TIMEOUT if http.use_ssl?

      request = Net::HTTP::Post.new(uri.request_uri.presence || "/")
      request["Content-Type"] = "application/json"
      request["User-Agent"] = "Cairn-Webhook/#{Cairn::VERSION}"
      request["X-Cairn-Event"] = name
      request["X-Cairn-Signature-256"] = signature
      request["X-Cairn-Delivery"] = SecureRandom.uuid
      request.body = body
      http.request(request)
    end
end
