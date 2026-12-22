require "net/http"

# Every outbound Link v1 request (SPEC §3): discovery, pairing, the
# connection check, previews and pushed events. Each goes through Cairn's
# address guard (Webhook::Address), with the connection's own allow_private
# rather than a global override; connects to the address that was checked
# (no re-resolution, so DNS rebinding cannot move it); ignores proxy
# variables; never follows a redirect; times out (3 s for previews, 10 s for
# the rest); and reads at most 1 MiB of the answer.
class Link::Client
  TIMEOUT = 10
  PREVIEW_TIMEOUT = 3
  MAX_BODY = 1.megabyte

  Response = Struct.new(:status, :body, :headers, keyword_init: true) do
    def json
      @json ||= JSON.parse(body.to_s)
    rescue JSON::ParserError
      nil
    end

    def success?
      status.between?(200, 299)
    end

    def error_code
      json&.dig("error", "code") if json.is_a?(Hash)
    end
  end

  # A request that never reached the peer, or came back unreadable.
  class Failed < StandardError; end

  def initialize(base, allow_private: false, token: nil)
    @base, @allow_private, @token = base.to_s.chomp("/"), allow_private, token
  end

  def get(path, timeout: TIMEOUT)
    request(Net::HTTP::Get.new(path), timeout: timeout)
  end

  def delete(path)
    request(Net::HTTP::Delete.new(path), timeout: TIMEOUT)
  end

  def post(path, body, headers: {}, timeout: TIMEOUT)
    post = Net::HTTP::Post.new(path)
    post["Content-Type"] = "application/json"
    headers.each { |name, value| post[name] = value }
    post.body = body
    request(post, timeout: timeout)
  end

  private
    def request(request, timeout:)
      uri = URI.parse(@base)
      addresses = Link::Address.resolve!(uri.host, allow_private: @allow_private)
      request["Accept"] = "application/json"
      request["User-Agent"] = "Cairn/#{Cairn::VERSION} (link/v1)"
      request["Authorization"] = "Bearer #{@token}" if @token
      Webhook::Address.reach(addresses) do |address|
        http = Net::HTTP.new(uri.host, uri.port, nil)
        http.ipaddr = address
        http.use_ssl = uri.scheme == "https"
        http.open_timeout = http.read_timeout = http.write_timeout = timeout
        http.ssl_timeout = timeout if http.use_ssl?
        read(http, request)
      end
    rescue Link::Address::Refused => error
      raise Failed, "Refused: #{error.message}"
    rescue URI::InvalidURIError, SocketError, SystemCallError, IOError, OpenSSL::SSL::SSLError, Timeout::Error => error
      raise Failed, "#{error.class.name.demodulize}: #{error.message}".truncate(200)
    end

    def read(http, request)
      status, headers, body = nil, {}, +""
      http.start do |connection|
        connection.request(request) do |response|
          status = response.code.to_i
          headers = response.to_hash
          response.read_body do |chunk|
            body << chunk
            raise Failed, "the answer was larger than 1 MiB" if body.bytesize > MAX_BODY
          end
        end
      end
      Response.new(status: status, body: body.force_encoding(Encoding::UTF_8).scrub, headers: headers)
    end
end
