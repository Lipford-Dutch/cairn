require "socket"
require "openssl"
require "base64"
require "securerandom"

# A push service on a free local port, for tests and scripts/accept.sh: it
# takes the POSTs a real one (FCM, Mozilla, Apple) would, records them, and
# answers 201 unless told otherwise for an endpoint (410 for one that has
# expired, say). Nothing leaves the machine.
#
#   service = FakePushService.start
#   browser = service.browser("pat-phone")   # an endpoint and keys, as a browser makes them
#   service.answer("pat-phone", 410)
#   service.requests                         # [{ path:, headers:, body: }]
#   browser.read(request)                    # the decrypted message
#   service.on_request { |request, status| } # called as each one arrives
class FakePushService
  Request = Data.define(:path, :headers, :body)

  # A browser's side of a subscription: its key pair and auth secret, so a
  # test can decrypt what was sent to it (RFC 8291, aes128gcm).
  class Browser
    attr_reader :endpoint, :p256dh, :auth

    def initialize(endpoint)
      @endpoint = endpoint
      @key = OpenSSL::PKey::EC.generate("prime256v1")
      @public = @key.public_key.to_octet_string(:uncompressed)
      @secret = SecureRandom.random_bytes(16)
      @p256dh = Base64.urlsafe_encode64(@public, padding: false)
      @auth = Base64.urlsafe_encode64(@secret, padding: false)
    end

    def read(request)
      body = request.body.b
      salt = body.byteslice(0, 16)
      key_length = body.getbyte(20)
      server_public = body.byteslice(21, key_length)
      ciphertext = body.byteslice(21 + key_length..)

      group = OpenSSL::PKey::EC::Group.new("prime256v1")
      shared = @key.dh_compute_key(OpenSSL::PKey::EC::Point.new(group, OpenSSL::BN.new(server_public, 2)))
      prk = hkdf(shared, @secret, "WebPush: info\0" + @public + server_public, 32)
      cipher = OpenSSL::Cipher.new("aes-128-gcm").decrypt
      cipher.key = hkdf(prk, salt, "Content-Encoding: aes128gcm\0", 16)
      cipher.iv = hkdf(prk, salt, "Content-Encoding: nonce\0", 12)
      cipher.auth_tag = ciphertext.byteslice(-16, 16)
      plain = cipher.update(ciphertext.byteslice(0, ciphertext.bytesize - 16)) + cipher.final
      plain.sub(/\x02\x00*\z/n, "").force_encoding("UTF-8")
    end

    private
      def hkdf(key, salt, info, length)
        OpenSSL::KDF.hkdf(key, salt: salt, info: info.b, hash: "SHA256", length: length)
      end
  end

  def self.start
    new.tap(&:start)
  end

  attr_reader :port

  def initialize
    @requests = []
    @answers = {}
    @lock = Mutex.new
  end

  def start
    @server = TCPServer.new("127.0.0.1", 0)
    @port = @server.addr[1]
    @thread = Thread.new { loop { serve(@server.accept) } rescue IOError }
  end

  def stop
    @server&.close
    @thread&.join(2)
  end

  def url(name)
    "http://127.0.0.1:#{port}/push/#{name}"
  end

  def on_request(&block)
    @listener = block
  end

  def browser(name)
    Browser.new(url(name))
  end

  def answer(name, status)
    @lock.synchronize { @answers["/push/#{name}"] = status }
  end

  def requests
    @lock.synchronize { @requests.dup }
  end

  def requests_to(name)
    requests.select { |request| request.path == "/push/#{name}" }
  end

  private
    def serve(socket)
      _method, path, _version = socket.gets.to_s.split
      headers = {}
      while (line = socket.gets) && line != "\r\n"
        name, value = line.split(":", 2)
        headers[name.downcase] = value.strip
      end
      body = socket.read(headers.fetch("content-length", "0").to_i).to_s
      request = Request.new(path: path, headers: headers, body: body)
      status = @lock.synchronize do
        @requests << request
        @answers.fetch(path, 201)
      end
      @listener&.call(request, status)
      socket.write("HTTP/1.1 #{status} Fake\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
    rescue IOError, SystemCallError
      nil
    ensure
      socket.close
    end
end
