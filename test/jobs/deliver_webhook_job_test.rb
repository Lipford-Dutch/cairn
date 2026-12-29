require "test_helper"
require "socket"

class DeliverWebhookJobTest < ActiveJob::TestCase
  setup do
    @alpha = projects(:alpha)
    @pat = members(:person)
  end

  def with_env(vars)
    before = vars.keys.index_with { |k| ENV[k] }
    vars.each { |k, v| v.nil? ? ENV.delete(k) : ENV[k] = v }
    yield
  ensure
    before.each { |k, v| v.nil? ? ENV.delete(k) : ENV[k] = v }
  end

  test "CAIRN_WEBHOOK_ALLOW permits LAN/Tailscale targets while ALWAYS blocking cloud metadata IPs" do
    with_env("CAIRN_ALLOW_LOCAL_WEBHOOKS" => nil, "CAIRN_WEBHOOK_ALLOW" => "100.64.0.0/10,192.168.1.0/24,169.254.0.0/16,fd00::/8,100.100.100.0/24,techat.local") do
      assert_nil Webhook::Address.problem_with("http://100.64.12.34:8080/hook")
      assert_nil Webhook::Address.problem_with("http://192.168.1.50/hook")
      assert_nil Webhook::Address.problem_with("http://techat.local/hooks/cairn")

      # Unlisted private IP is still blocked
      assert_not_nil Webhook::Address.problem_with("http://10.0.0.5/hook")

      # Cloud metadata IPs and hostname are ALWAYS blocked even when their CIDR is in CAIRN_WEBHOOK_ALLOW
      [
        "http://169.254.169.254/latest/meta-data",
        "http://[fd00:ec2::254]/latest/meta-data",
        "http://100.100.100.200/latest/meta-data",
        "http://[::ffff:169.254.169.254]/latest/meta-data",
        "http://metadata.google.internal/computeMetadata/v1/"
      ].each do |url|
        assert_not_nil Webhook::Address.problem_with(url), "expected #{url} to be blocked"
        uri = URI.parse(url)
        assert_raises(Webhook::Address::Refused, "expected resolve! to refuse #{url}") do
          Webhook::Address.resolve!(uri.host)
        end
      end
    end
  end

  # What reaches a cloud's metadata or credentials, by any way of writing it.
  METADATA = %w[
    169.254.169.254 169.254.170.2 169.254.170.23 100.100.100.200 168.63.129.16 192.0.0.192 fd00:ec2::254 fd00:ec2::23 fd20:ce::254
    ::ffff:169.254.169.254 ::169.254.169.254 64:ff9b::a9fe:a9fe 64:ff9b:1::a9fe:a9fe 2002:a9fe:a9fe::1 64:ff9b::6464:64c8
    64:ff9b:1:a9fe:a9:fe00:: 64:ff9b:1:aaa9:fe:a9fe:: 64:ff9b:1:bb:a9:fea9:fe00:: 64:ff9b:1:cc::a9fe:a9fe
  ].freeze

  test "no switch or list lets a webhook or a connected app reach cloud metadata" do
    [ { "CAIRN_ALLOW_LOCAL_WEBHOOKS" => "1", "CAIRN_WEBHOOK_ALLOW" => nil },
      { "CAIRN_ALLOW_LOCAL_WEBHOOKS" => nil, "CAIRN_WEBHOOK_ALLOW" => "0.0.0.0/0,::/0,metadata.goog" } ].each do |env|
      with_env(env) do
        METADATA.each do |ip|
          assert_match(/cloud metadata/, Webhook::Address.problem_with("http://#{ip.include?(":") ? "[#{ip}]" : ip}/").to_s, ip)
          assert_raises(Webhook::Address::Refused, ip) { Webhook::Address.resolve!(ip) }
          assert_raises(Link::Address::Refused, ip) { Link::Address.resolve!(ip, allow_private: true) }
        end
        %w[ metadata.goog metadata.google.internal METADATA.google.internal. ].each do |name|
          assert_match(/cloud metadata/, Webhook::Address.problem_with("http://#{name}/").to_s, name)
        end
        assert_nil Webhook::Address.problem_with("http://10.0.0.5/hook")
        assert_nil Webhook::Address.problem_with("http://[fd12::1]/hook")
      end
    end
  end

  test "the IPv4 address in a translated one is read from where each standard format puts it" do
    # 192.0.2.33, as in the table of RFC 6052, 2.4, on NAT64's local range.
    { "64:ff9b:1:c000:2:2100::" => 48, "64:ff9b:1:aac0:0:221::" => 56, "64:ff9b:1:bb:c0:2:2100:0" => 64, "64:ff9b:1:cc::192.0.2.33" => 96,
      "64:ff9b::192.0.2.33" => 96, "2002:c000:221::1" => 16, "::192.0.2.33" => 96 }.each do |ip, prefix|
      assert_includes Webhook::Address.carried_ipv4s(IPAddr.new(ip)).map(&:to_s), "192.0.2.33", "#{ip} (/#{prefix})"
    end
    assert_empty Webhook::Address.carried_ipv4s(IPAddr.new("2606:4700:4700::1111"))
  end

  test "every way of writing an internal address in IPv6 is blocked, and a public one is not" do
    with_env("CAIRN_ALLOW_LOCAL_WEBHOOKS" => nil, "CAIRN_WEBHOOK_ALLOW" => nil) do
      %w[ :: ::1 ::127.0.0.1 ::ffff:10.0.0.5 fe80::1 fec0::1 fd12::1 64:ff9b::a00:5 64:ff9b:1::a00:5 2002:a00:5::1 ::ffff:0:10.0.0.5 2001::1 ].each do |ip|
        assert Webhook::Address.internal_ip?(ip), ip
        assert_not_nil Webhook::Address.problem_with("http://[#{ip}]/hook"), ip
      end
      assert_nil Webhook::Address.problem_with("https://[2606:4700:4700::1111]/hook")
    end
  end

  test "a name that points inside by the time of delivery is refused, and nothing is sent" do
    with_env("CAIRN_ALLOW_LOCAL_WEBHOOKS" => nil, "CAIRN_WEBHOOK_ALLOW" => nil) do
      webhook, = Webhook.add(project: @alpha, by: @pat, url: "https://hooks.example.com/cairn", events: [ "card.moved" ])
      original = Resolv.method(:getaddresses)
      Resolv.define_singleton_method(:getaddresses) { |_host| [ "93.184.216.34", "10.0.0.5" ] }
      job = DeliverWebhookJob.new
      job.define_singleton_method(:post) { |*| raise "it connected" }
      job.perform(webhook, "card.moved", { event: "card.moved" })
      assert_equal [ "Refused: hooks.example.com is on this machine or a private network" ], webhook.deliveries.map(&:error)
    ensure
      Resolv.define_singleton_method(:getaddresses, original) if original
    end
  end

  test "when one address of a name cannot be reached the next is tried, in turn by family" do
    list = %w[ 2606:4700::1 2606:4700::2 104.16.0.1 104.16.0.2 ]
    tried = []
    answer = Webhook::Address.reach(list) do |address|
      tried << address
      raise Errno::EHOSTUNREACH if address.include?(":")
      address
    end
    assert_equal [ %w[ 2606:4700::1 104.16.0.1 ], "104.16.0.1" ], [ tried, answer ]

    tried = []
    assert_raises(Errno::ECONNREFUSED) { Webhook::Address.reach(%w[ 104.16.0.1 104.16.0.2 2606:4700::1 ]) { |address| tried << address and raise Errno::ECONNREFUSED } }
    assert_equal %w[ 104.16.0.1 2606:4700::1 ], tried, "two at most"
    tried = []
    assert_raises(Net::ReadTimeout) { Webhook::Address.reach(list) { |address| tried << address and raise Net::ReadTimeout } }
    assert_equal 1, tried.size, "what may have been sent is not sent to another"
  end

  test "a webhook is delivered over IPv4 when its IPv6 address does not answer" do
    server = TCPServer.new("127.0.0.1", 0)
    thread = Thread.new do
      client = server.accept
      while (line = client.gets) && line != "\r\n"; end
      client.write("HTTP/1.1 200 OK\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
      client.close
    end
    original = Resolv.method(:getaddresses)
    Resolv.define_singleton_method(:getaddresses) { |_host| [ "::1", "127.0.0.1" ] }
    with_env("CAIRN_ALLOW_LOCAL_WEBHOOKS" => "1") do
      webhook, = Webhook.add(project: @alpha, by: @pat, url: "http://hooks.example.com:#{server.addr[1]}/cairn", events: [ "card.moved" ])
      DeliverWebhookJob.perform_now(webhook, "card.moved", { event: "card.moved" })
      assert_equal [ 200 ], webhook.deliveries.map(&:status_code)
    end
  ensure
    Resolv.define_singleton_method(:getaddresses, original) if original
    server&.close
    thread&.kill
  end

  test "streams response body with a 4 KB cap and ignores http_proxy env var" do
    server = TCPServer.new("127.0.0.1", 0)
    port = server.addr[1]
    big_body = "E" * 64_000
    thread = Thread.new do
      client = server.accept
      while (line = client.gets) && line != "\r\n"; end
      client.write("HTTP/1.1 400 Bad Request\r\nContent-Length: #{big_body.bytesize}\r\nConnection: close\r\n\r\n")
      begin
        client.write(big_body)
      rescue Errno::EPIPE, Errno::ECONNRESET
        # Client intentionally closed early after reading 4 KB
      end
      client.close
    end

    with_env("CAIRN_ALLOW_LOCAL_WEBHOOKS" => "1", "http_proxy" => "http://127.0.0.1:1", "HTTP_PROXY" => "http://127.0.0.1:1") do
      webhook, = Webhook.add(project: @alpha, by: @pat, url: "http://127.0.0.1:#{port}/hook", events: [ "card.moved" ])
      delivery_id = "deliv-bounded-123"
      DeliverWebhookJob.perform_now(webhook, "card.moved", { event: "card.moved" }, delivery_id: delivery_id)
      thread.join(5)

      delivery = webhook.deliveries.last
      assert_not_nil delivery
      assert_equal "card.moved", delivery.event
      assert_equal delivery_id, delivery.delivery_id
      assert_equal 400, delivery.status_code
      assert_equal "400 Bad Request", delivery.error
      assert_equal 4.kilobytes, delivery.response_snippet.bytesize
    end
  ensure
    server&.close
    thread&.kill
  end

  test "retries 500 responses with stable X-Cairn-Delivery header and records attempts" do
    server = TCPServer.new("127.0.0.1", 0)
    port = server.addr[1]
    seen_delivery_ids = []
    thread = Thread.new do
      2.times do |i|
        client = server.accept
        headers = {}
        while (line = client.gets) && line != "\r\n"
          name, value = line.split(":", 2)
          headers[name.downcase] = value.to_s.strip if value
        end
        client.read(headers["content-length"].to_i)
        seen_delivery_ids << headers["x-cairn-delivery"]
        if i == 0
          client.write("HTTP/1.1 503 Service Unavailable\r\nContent-Length: 4\r\nConnection: close\r\n\r\nbusy")
        else
          client.write("HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok")
        end
        client.close
      end
    end

    with_env("CAIRN_ALLOW_LOCAL_WEBHOOKS" => "1") do
      webhook, = Webhook.add(project: @alpha, by: @pat, url: "http://127.0.0.1:#{port}/hook", events: [ "card.moved" ])
      delivery_id = SecureRandom.uuid

      perform_enqueued_jobs do
        DeliverWebhookJob.perform_later(webhook, "card.moved", { event: "card.moved" }, delivery_id: delivery_id)
      end
      thread.join(5)

      assert_equal [ delivery_id, delivery_id ], seen_delivery_ids
      deliveries = webhook.deliveries.order(:id).to_a
      assert_equal 2, deliveries.size
      assert_equal [ 503, 200 ], deliveries.map(&:status_code)
      assert_equal [ 1, 2 ], deliveries.map(&:attempt)
      assert_equal [ delivery_id, delivery_id ], deliveries.map(&:delivery_id)
      assert deliveries.first.failed?
      assert deliveries.second.succeeded?
      assert webhook.reload.healthy?
    end
  ensure
    server&.close
    thread&.kill
  end
end
