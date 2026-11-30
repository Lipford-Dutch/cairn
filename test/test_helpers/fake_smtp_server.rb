require "socket"

# A mail server on a free local port that accepts every message and keeps it,
# for tests and scripts/accept.sh. It speaks just enough SMTP for Net::SMTP
# (no TLS, no login), so nothing leaves the machine.
#
#   smtp = FakeSmtpServer.start
#   smtp.env                 # CAIRN_SMTP_* pointing Cairn at it
#   smtp.messages            # [{ from:, to: [...], data: }] in the order received
#   smtp.on_message { |message| }  # called as each one arrives
class FakeSmtpServer
  Message = Data.define(:from, :to, :data) do
    def mail
      Mail.new(data)
    end
  end

  def self.start
    new.tap(&:start)
  end

  attr_reader :port

  def initialize
    @messages = []
    @lock = Mutex.new
  end

  def start
    @server = TCPServer.new("127.0.0.1", 0)
    @port = @server.addr[1]
    @thread = Thread.new { loop { Thread.new(@server.accept) { |socket| serve(socket) } } rescue IOError }
  end

  def stop
    @server&.close
    @thread&.join(2)
  end

  def on_message(&block)
    @listener = block
  end

  def env
    { "CAIRN_SMTP_HOST" => "127.0.0.1", "CAIRN_SMTP_PORT" => port.to_s, "CAIRN_SMTP_TLS" => "none",
      "CAIRN_SMTP_FROM" => "cairn@example.test" }
  end

  def messages
    @lock.synchronize { @messages.dup }
  end

  private
    def serve(socket)
      from, to = nil, []
      socket.write("220 fake ESMTP\r\n")
      while (line = socket.gets)
        case line
        when /\AEHLO/i, /\AHELO/i then socket.write("250 fake\r\n")
        when /\AMAIL FROM:\s*<?([^>\s]*)>?/i then from = $1; socket.write("250 OK\r\n")
        when /\ARCPT TO:\s*<?([^>\s]*)>?/i then to << $1; socket.write("250 OK\r\n")
        when /\ADATA/i
          socket.write("354 go ahead\r\n")
          data = +""
          while (body_line = socket.gets) && body_line != ".\r\n"
            data << body_line.sub(/\A\./, "")
          end
          message = Message.new(from: from, to: to, data: data)
          @lock.synchronize { @messages << message }
          @listener&.call(message)
          from, to = nil, []
          socket.write("250 OK\r\n")
        when /\AQUIT/i then socket.write("221 bye\r\n"); break
        else socket.write("250 OK\r\n")
        end
      end
    rescue IOError, SystemCallError
      nil
    ensure
      socket.close
    end
end
