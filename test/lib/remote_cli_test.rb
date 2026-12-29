require "test_helper"
require "cairn/remote_cli"
require "socket"
require "open3"

# bin/cairn's commands for a Cairn somewhere else, against a stand-in server
# that keeps what it was sent.
class RemoteCliTest < ActiveSupport::TestCase
  Sent = ::Data.define(:method, :path, :headers, :body)

  setup do
    @home = Dir.mktmpdir
    @sent, @answers = [], []
    @server = TCPServer.new("127.0.0.1", 0)
    @url = "http://127.0.0.1:#{@server.addr[1]}"
    @serving = Thread.new { loop { serve(@server.accept) } }
  end

  teardown do
    @serving.kill
    @server.close
    FileUtils.rm_rf(@home)
  end

  test "login checks the token, then keeps it for its owner's eyes" do
    answer 200, { member: { name: "Pat" }, scopes: [ "read" ] }
    assert_equal 0, run_cli("login", "--url", @url, stdin: "cairnp_abc\n")
    assert_equal "Bearer cairnp_abc", @sent.last.headers["authorization"]
    assert_match(/as Pat \(read\)/, @out)
    assert_not_includes @out + @err, "cairnp_abc"
    path = "#{@home}/.config/cairn/profiles.json"
    assert_equal "100600", File.stat(path).mode.to_s(8)
    assert_equal({ "default" => { "url" => @url, "token" => "cairnp_abc" } }, JSON.parse(File.read(path)))
  end

  test "a token that does not work is not kept" do
    answer 401, { error: "No." }
    assert_equal 1, run_cli("login", "--url", @url, "--token", "cairnp_x")
    assert_match(/401 No\./, @err)
    assert_not File.exist?("#{@home}/.config/cairn/profiles.json")
  end

  test "a saved token goes only where it was saved for" do
    save_profile("default", "http://127.0.0.1:1", "cairnp_secret")
    assert_equal 1, run_cli("projects", "--url", @url)
    assert_match(/no token for/, @err)
    assert_empty @sent

    save_profile("default", @url, "cairnp_secret")
    answer 302, {}, "Location" => "http://127.0.0.1:1/elsewhere"
    assert_equal 1, run_cli("projects")
    assert_equal 1, @sent.size
  end

  test "commands ask the API, and print what it says" do
    save_profile("work", @url, "cairn_abc")
    ok = { "id" => 7 }
    {
      %w[ projects ] => "GET /api/projects",
      %w[ projects show 3 ] => "GET /api/projects/3",
      %w[ board list 3 ] => "GET /api/projects/3/boards?limit=200",
      %w[ card create 3 Fix the door --due 2026-12-24 ] => [ "POST /api/boards/3/cards", { "title" => "Fix the door", "due_on" => "2026-12-24" } ],
      %w[ card move 3 4 ] => [ "PATCH /api/cards/3", { "column_id" => "4" } ],
      %w[ card update 3 --priority urgent ] => [ "PATCH /api/cards/3", { "priority" => "urgent" } ],
      [ "card", "update", "3", "--priority", "" ] => [ "PATCH /api/cards/3", { "priority" => "" } ],
      %w[ todo done 3 ] => [ "PATCH /api/todos/3", { "completed" => true } ],
      %w[ card comment 3 -- --looks good ] => [ "POST /api/cards/3/comments", { "body" => "--looks good" } ],
      %w[ note create 3 Spec --body x --draft ] => [ "POST /api/projects/3/notes", { "title" => "Spec", "draft" => true, "body" => "x" } ],
      %w[ work next --wait 5 ] => [ "POST /api/work/next", { "wait" => "5" } ],
      %w[ work report 3 abc finished --message ok ] => [ "POST /api/work/3/report", { "claim" => "abc", "status" => "finished", "message" => "ok" } ],
      %w[ events --after 9 ] => "GET /api/events?after=9",
      %w[ api post cards/3/archive ] => "POST /api/cards/3/archive"
    }.each do |words, (line, body)|
      answer 200, ok
      assert_equal 0, run_cli(*words, env: { "CAIRN_PROFILE" => "work" }), "#{words}: #{@err}"
      assert_equal line, "#{@sent.last.method} #{@sent.last.path}"
      assert_equal body, JSON.parse(@sent.last.body), words.inspect if body
      assert_equal ok, JSON.parse(@out)
    end
  end

  test "files go up and come down, under a plain name" do
    Dir.chdir(@home) do
      File.binwrite("a.bin", "\x00\xFFhi".b)
      answer 201, { data: [] }
      assert_equal 0, run_cli("file", "upload", "3", "a.bin", **as_token)
      assert_includes @sent.last.body, "\x00\xFFhi".b

      answer 200, "bytes"
      answer 200, { filename: "../../evil" }
      assert_equal 0, run_cli("file", "download", "9", **as_token)
      assert_equal "bytes", File.read("evil")
      answer 200, "bytes"
      answer 200, { filename: "evil" }
      assert_equal 1, run_cli("file", "download", "9", **as_token)
      assert_match(/already here/, @err)
    end
  end

  test "mcp passes each message on and answers on stdout alone" do
    answer 200, { jsonrpc: "2.0", id: 1, result: { protocolVersion: "2025-06-18" } }
    answer 202, ""
    answer 500, "<html>"
    lines = [ { jsonrpc: "2.0", id: 1, method: "initialize" }, { jsonrpc: "2.0", method: "notifications/initialized" }, { jsonrpc: "2.0", id: 2, method: "tools/list" } ]
    assert_equal 0, run_cli("mcp", stdin: lines.map(&:to_json).join("\n") + "\nnot json\n", **as_token)

    assert_equal %w[ /mcp /mcp /mcp ], @sent.map(&:path)
    assert_equal "2025-06-18", @sent.last.headers["mcp-protocol-version"]
    answers = @out.lines.map { |line| JSON.parse(line) }
    assert_equal [ 1, 2, nil ], answers.map { |found| found["id"] }
    assert_equal [ nil, -32_000, -32_700 ], answers.map { |found| found.dig("error", "code") }
  end

  test "a wrong use says so and exits 2; a refusal exits 1" do
    [ %w[ card ], %w[ card show x ], %w[ projects --nope ], %w[ board create ], %w[ card update 3 ], %w[ api PUT /x ] ].each do |words|
      assert_equal 2, run_cli(*words, **as_token), words.inspect
    end
    assert_empty @sent
    answer 404, { error: "Not found." }
    assert_equal 1, run_cli("card", "show", "3", **as_token)
    assert_equal "cairn: 404 Not found.\n", @err
    assert_empty @out
  end

  test "a list goes on from a cursor, or gets every page with --all" do
    %w[ card todo note file ].each do |kind|
      path = "/api/projects/3/#{kind == "file" ? "files" : "#{kind}s"}"
      answer 200, { data: [ { id: 1 } ], next_cursor: "c1" }
      assert_equal 0, run_cli(kind, "list", "3", "--cursor", "c0", **as_token), @err
      assert_equal "GET #{path}?limit=200&cursor=c0", "#{@sent.last.method} #{@sent.last.path}"

      answer 200, { data: [ { id: 1 }, { id: 2 } ], next_cursor: "c1" }
      answer 200, { data: [ { id: 3 } ], next_cursor: nil }
      assert_equal 0, run_cli(kind, "list", "3", "--all", **as_token), @err
      assert_equal [ "#{path}?limit=200", "#{path}?limit=200&cursor=c1" ], @sent.last(2).map(&:path)
      assert_equal({ "data" => [ { "id" => 1 }, { "id" => 2 }, { "id" => 3 } ], "next_cursor" => nil }, JSON.parse(@out))
    end
  end

  test "work report sends a failure's exit status, and a refused report exits non-zero" do
    answer 200, { status: "failed" }
    assert_equal 0, run_cli("work", "report", "3", "abc", "failed", "--exit-status", "4", "--message", "Broke", **as_token), @err
    assert_equal({ "claim" => "abc", "status" => "failed", "message" => "Broke", "exit_status" => 4 }, JSON.parse(@sent.last.body))

    assert_equal 2, run_cli("work", "report", "3", "abc", "failed", "--exit-status", "x", **as_token)
    answer 409, { error: "Refused: it was cancelled by Pat Person; stop working on it." }
    assert_equal 1, run_cli("work", "report", "3", "abc", "failed", **as_token)
    assert_match(/409 Refused: it was cancelled by Pat Person/, @err)
  end

  test "what the server says cannot drive the terminal: control characters are dropped or escaped" do
    nasty = "a\e]0;owned\a\u009b31mb\u007fc\r"
    clean = "a]0;owned31mbc"
    answer 200, "# #{nasty}\n\tindented\n"
    assert_equal 0, run_cli("card", "show", "3", "--markdown", **as_token)
    assert_equal "# #{clean}\n\tindented\n", @out

    answer 200, nasty
    run_cli("api", "get", "/x", **as_token)
    assert_equal "#{clean}\n", @out

    answer 404, { error: nasty }
    run_cli("card", "show", "3", **as_token)
    assert_equal "cairn: 404 #{clean}\n", @err

    answer 200, { member: { name: nasty }, scopes: [ "read" ] }
    run_cli("login", "--url", @url, "--token", "cairnp_x")
    assert_match(/ as #{Regexp.escape(clean)} \(read\)/, @out)

    # JSON keeps every character, escaped.
    { [ "card", "show", "3" ] => { title: nasty }, [ "card", "list", "3", "--all" ] => { data: [ nasty ], next_cursor: nil },
      [ "events", "--after", "1" ] => { data: [ nasty ] } }.each do |words, body|
      answer 200, body
      assert_equal 0, run_cli(*words, **as_token), @err
      assert_no_match(/[\u0000-\u0009\u000b-\u001f\u007f-\u009f]/, @out, words.inspect)
      assert_equal JSON.parse(body.to_json), JSON.parse(@out)
    end

    Dir.chdir(@home) do
      answer 200, "bytes"
      answer 200, { filename: "plan\e[2J.txt" }
      assert_equal 0, run_cli("file", "download", "9", **as_token)
      assert_equal [ "plan[2J.txt\n", "bytes" ], [ @out, File.read("plan[2J.txt") ]
    end
  end

  test "an answer that is not the JSON expected is a sentence, with nothing of it on the terminal" do
    commands = [ %w[ events ], %w[ events --follow ], %w[ login --token cairnp_x ] + [ "--url", @url ], %w[ card list 3 --all ], %w[ file download 9 ] ]
    [ "\e]0;owned\a\u009b31m", "{\"data\": \e[2J", "[]", "{}", "" ].each do |body|
      commands.each do |words|
        next if body == "{}" && (words.first == "file" || words == %w[ events ])

        answer 200, "bytes" if words.first == "file"
        answer 200, body
        assert_equal 1, run_cli(*words, **as_token), "#{words} #{body.inspect}"
        assert_match(/\Acairn: Cairn's answer was not (JSON|what this command expects); .*\n\z/, @err)
        assert_no_match(/[\u0000-\u0009\u000b-\u001f\u007f-\u009f]|owned/, @out + @err)
        @answers.clear
      end
    end
    assert_not File.exist?("#{@home}/.config/cairn/profiles.json")

    # Bytes that are no text at all.
    answer 200, "\xFF\e[2J".b
    assert_equal 0, run_cli("card", "show", "3", **as_token), @err
    assert_no_match(/\e/, @out)
  end

  test "it warns of a token sent in the open" do
    run_cli("projects", env: { "CAIRN_URL" => "http://cairn.invalid", "CAIRN_TOKEN" => "cairnp_x" })
    assert_match(/not https/, @err)
  end

  test "bin/cairn runs it without Rails, and its own commands as ever" do
    bare = { "BUNDLE_GEMFILE" => nil, "RUBYOPT" => nil }
    out, status = Open3.capture2(bare, RbConfig.ruby, "--disable-gems", Rails.root.join("bin/cairn").to_s, "projects", "--help")
    assert status.success?
    assert_match(/Usage: cairn/, out)
    out, = Open3.capture2(bare, RbConfig.ruby, "--disable-gems", Rails.root.join("bin/cairn").to_s, "help")
    %w[ user search agent backup restore import calendar login mcp ].each { |command| assert_match(/^\s+.*\b#{command}\b/, out) }
  end

  private
    def as_token
      { env: { "CAIRN_URL" => @url, "CAIRN_TOKEN" => "cairnp_x" } }
    end

    def answer(status, body, headers = {})
      @answers << [ status, body, headers ]
    end

    def run_cli(*words, stdin: "", env: {})
      out, err = StringIO.new, StringIO.new
      Cairn::RemoteCli.new(words, stdin: StringIO.new(stdin), stdout: out, stderr: err, env: { "HOME" => @home }.merge(env)).run
    ensure
      @out, @err = out.string, err.string
    end

    def save_profile(name, url, token)
      FileUtils.mkdir_p("#{@home}/.config/cairn")
      File.write("#{@home}/.config/cairn/profiles.json", { name => { url: url, token: token } }.to_json)
    end

    def serve(socket)
      method, path = socket.gets.split
      headers = {}
      while (line = socket.gets.chomp).present?
        key, value = line.split(": ", 2)
        headers[key.downcase] = value
      end
      @sent << Sent.new(method, path, headers, socket.read(headers["content-length"].to_i))
      status, body, more = @answers.shift || [ 500, { error: "nothing to say" }, {} ]
      type = body.is_a?(String) ? "text/plain" : "application/json"
      body = body.to_json unless body.is_a?(String)
      socket.write "HTTP/1.1 #{status} Status\r\nContent-Type: #{type}\r\nContent-Length: #{body.bytesize}\r\nConnection: close\r\n"
      more.each { |key, value| socket.write "#{key}: #{value}\r\n" }
      socket.write "\r\n#{body}"
    ensure
      socket.close
    end
end
