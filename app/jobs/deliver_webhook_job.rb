require "net/http"

# Sends one outbound webhook delivery (v0.4+): POSTs the JSON payload, signed
# with the webhook's secret, to the webhook's address, waiting at most five
# seconds. It connects directly to the addresses checked by Webhook::Address
# (bypassing http_proxy env vars), does not follow redirects, streams responses
# with a 4 KB cap so unbounded bodies never OOM the worker, records every
# attempt in webhook_deliveries, and retries transient failures up to 8 times
# with exponential backoff and a stable X-Cairn-Delivery header.
class DeliverWebhookJob < ApplicationJob
  class RetryableError < StandardError; end

  queue_as :default

  TIMEOUT = 5
  MAX_RESPONSE_BYTES = WebhookDelivery::MAX_SNIPPET_BYTES
  MAX_ATTEMPTS = 8
  RETRYABLE_STATUSES = [ 408, 429 ].freeze

  discard_on ActiveJob::DeserializationError
  retry_on RetryableError, wait: ->(executions) { (2**(executions - 1)) * 5.seconds }, attempts: MAX_ATTEMPTS

  def perform(webhook, name, payload, delivery_id: nil)
    return unless webhook.active?

    delivery_id = delivery_id.presence || SecureRandom.uuid
    attempt = [ executions.to_i, 1 ].max
    body = payload.to_json
    uri = URI.parse(webhook.url)
    problem = Webhook::Address.problem_with(webhook.url)
    if problem
      return webhook.record_delivery(
        error: "Refused: the address #{problem}",
        event: name, delivery_id: delivery_id, attempt: attempt, payload_json: body
      )
    end

    code, message, snippet = Webhook::Address.reach(Webhook::Address.resolve!(uri.host)) do |address|
      post(uri, address, body, name, webhook.sign(body), delivery_id)
    end
    error = code.between?(200, 299) ? nil : "#{code} #{message}".strip
    webhook.record_delivery(
      status: code, error: error, response_snippet: (error ? snippet : nil),
      event: name, delivery_id: delivery_id, attempt: attempt, payload_json: body
    )
    raise RetryableError, error if error && retryable_status?(code)
  rescue Webhook::Address::Refused => error
    webhook.record_delivery(
      error: "Refused: #{error.message}",
      event: name, delivery_id: delivery_id, attempt: attempt, payload_json: body
    )
  rescue URI::InvalidURIError => error
    webhook.record_delivery(
      error: "InvalidURIError: #{error.message}",
      event: name, delivery_id: delivery_id, attempt: attempt, payload_json: body
    )
  rescue Net::OpenTimeout, Net::ReadTimeout, Net::WriteTimeout
    msg = "Timed out after #{TIMEOUT} seconds"
    webhook.record_delivery(
      error: msg, event: name, delivery_id: delivery_id, attempt: attempt, payload_json: body
    )
    raise RetryableError, msg
  rescue SocketError, SystemCallError, IOError, OpenSSL::SSL::SSLError => error
    msg = "#{error.class.name.demodulize}: #{error.message}"
    webhook.record_delivery(
      error: msg, event: name, delivery_id: delivery_id, attempt: attempt, payload_json: body
    )
    raise RetryableError, msg
  end

  private
    def retryable_status?(code)
      code >= 500 || RETRYABLE_STATUSES.include?(code)
    end

    def post(uri, address, body, name, signature, delivery_id)
      # Explicitly pass nil as proxy_address so http_proxy env vars cannot bypass SSRF checks.
      http = Net::HTTP.new(uri.host, uri.port, nil)
      http.ipaddr = address
      http.use_ssl = uri.scheme == "https"
      http.open_timeout = http.read_timeout = http.write_timeout = TIMEOUT
      http.ssl_timeout = TIMEOUT if http.use_ssl?

      request = Net::HTTP::Post.new(uri.request_uri.presence || "/")
      request["Content-Type"] = "application/json"
      request["User-Agent"] = "Cairn-Webhook/#{Cairn::VERSION}"
      request["X-Cairn-Event"] = name
      request["X-Cairn-Signature-256"] = signature
      request["X-Cairn-Delivery"] = delivery_id
      request.body = body

      code = nil
      message = nil
      snippet = +""

      catch(:body_limit_reached) do
        http.start do |conn|
          conn.request(request) do |response|
            code = response.code.to_i
            message = response.message.to_s
            response.read_body do |chunk|
              remaining = MAX_RESPONSE_BYTES - snippet.bytesize
              if remaining.positive?
                snippet << chunk.byteslice(0, remaining)
              end
              throw :body_limit_reached if snippet.bytesize >= MAX_RESPONSE_BYTES
            end
          end
        end
      end

      [ code, message, snippet.scrub.strip.presence ]
    end
end
