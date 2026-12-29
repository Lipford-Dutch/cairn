# frozen_string_literal: true

require "json"

module Cairn
  # The commands of bin/cairn that work on a Cairn somewhere else, over its
  # HTTP API: login, projects, board, card, todo, note, file, events, work,
  # api and mcp. Only Ruby's standard library, and none of Rails, so it starts
  # at once and runs from a bare copy of the source on any machine.
  #
  # Where and as whom: --url and --token, or CAIRN_URL and CAIRN_TOKEN, or a
  # profile saved by `cairn login` (--profile, CAIRN_PROFILE or "default") in
  # ~/.config/cairn/profiles.json. A saved token is only ever sent to the
  # address it was saved with.
  class RemoteCli
    COMMANDS = %w[ login projects board card todo note file events work api mcp ].freeze

    USAGE = <<~TEXT
      Usage: cairn <command> [options]

        login [--url URL]                       Save a token for a Cairn (asks for it)
        projects                                List your projects
        projects show ID | create NAME
        board list PROJECT | show ID | create PROJECT NAME
        card list PROJECT | show ID [--markdown] | create BOARD TITLE [--description T] [--due DATE] [--priority P] [--column ID]
        card update ID [--title T] [--description T] [--due DATE] [--priority P] | move ID COLUMN | comment ID TEXT | archive ID
        todo list PROJECT | show ID [--markdown] | create LIST TITLE [--notes T] [--due DATE]
        todo done ID | reopen ID | update ID [--title T] [--notes T] [--due DATE] | comment ID TEXT
        note list PROJECT | show ID [--markdown] | create PROJECT TITLE [--body T] [--draft] | update ID [--title T] [--body T]
        file list PROJECT | show ID | upload PROJECT PATH... | download ID [--output PATH]
        events [--after CURSOR] [--wait SECONDS] [--follow]
        work next [--wait SECONDS] | show ID | report ID CLAIM STATUS [--message T] [--exit-status N]
        api METHOD PATH [--data JSON]           Any call (docs/AGENTS-API.md); --data - reads stdin
        mcp                                     Serve MCP on stdin and stdout, for a program that cannot use HTTP

      A list gives a page of up to 200: --cursor C goes on from a page's next_cursor, --all gets every page.
      Anywhere: --url URL, --token TOKEN, --profile NAME (or CAIRN_URL, CAIRN_TOKEN, CAIRN_PROFILE).
      A text option given as - reads stdin. Answers are JSON.
    TEXT

    FLAGS = %w[ markdown draft follow help all ].freeze
    WITH_VALUE = %w[ url token profile title description notes body due priority column data output after wait message cursor
      exit-status ].freeze
    PAGE = 200
    LONGEST_WAIT = 25
    TIMEOUT = 60

    # What went wrong, and the exit status: 1 a refusal or failure, 2 usage.
    class Failure < StandardError
      attr_reader :status

      def initialize(message, status = 1)
        super(message)
        @status = status
      end
    end

    def initialize(argv, stdin: $stdin, stdout: $stdout, stderr: $stderr, env: ENV)
      @argv, @stdin, @stdout, @stderr, @env = argv.dup, stdin, stdout, stderr, env
    end

    # Returns the exit status.
    def run
      command = @argv.shift
      @options, @words = read_arguments(@argv)
      if @options["help"]
        @stdout.puts USAGE
        return 0
      end

      send(:"run_#{command}")
      0
    rescue Failure => error
      @stderr.puts "cairn: #{plain(error.message)}"
      error.status
    rescue Interrupt
      130
    rescue Errno::EPIPE
      0
    end

    private
      # --- arguments

      def read_arguments(argv)
        options, words = {}, []
        until argv.empty?
          word = argv.shift
          if word == "--"
            words.concat(argv.slice!(0..))
          elsif word.start_with?("--")
            name, value = word.delete_prefix("--").split("=", 2)
            if FLAGS.include?(name) then options[name] = true
            elsif WITH_VALUE.include?(name)
              value = argv.shift if value.nil?
              raise usage("--#{name} needs a value") if value.nil?

              options[name] = value
            else raise usage("unknown option --#{name}")
            end
          else
            words << word
          end
        end
        [ options, words ]
      end

      def usage(message)
        Failure.new("#{message}\n\n#{USAGE}", 2)
      end

      def word(name)
        @words.shift or raise usage("give #{name}")
      end

      def id(name)
        given = word(name)
        given.match?(/\A\d+\z/) ? given : raise(usage("#{name} must be a number, not #{given}"))
      end

      def words(name)
        raise usage("give #{name}") if @words.empty?

        text(@words.slice!(0..).join(" "))
      end

      # A value, or with - everything on stdin.
      def text(value)
        value == "-" ? @stdin.read : value
      end

      # The options given, under the API's names for them.
      def fields(names)
        names.each_with_object({}) { |(option, field), found| found[field] = text(@options[option]) if @options.key?(option) }
      end

      def action(*known, default: nil)
        given = @words.first && known.include?(@words.first) ? @words.shift : nil
        given || (default if @words.empty?) || raise(usage("give one of: #{known.join(", ")}"))
      end

      # --- commands

      def run_projects
        case action("list", "show", "create", default: "list")
        when "list" then say get("/api/projects")
        when "show" then say get("/api/projects/#{id("a project's id")}")
        when "create" then say post("/api/projects", "name" => words("a name"))
        end
      end

      def run_board
        case action("list", "show", "create")
        when "list" then list("/api/projects/#{id("a project's id")}/boards")
        when "show" then say get("/api/boards/#{id("a board's id")}")
        when "create" then say post("/api/projects/#{id("a project's id")}/boards", "name" => words("a name"))
        end
      end

      def run_card
        details = { "title" => "title", "description" => "description", "due" => "due_on", "priority" => "priority", "column" => "column_id" }
        case action("list", "show", "create", "update", "move", "comment", "archive")
        when "list" then list("/api/projects/#{id("a project's id")}/cards")
        when "show" then show("cards", id("a card's id"))
        when "create"
          board = id("a board's id")
          say post("/api/boards/#{board}/cards", { "title" => words("a title") }.merge(fields(details.except("title"))))
        when "update" then say patch("/api/cards/#{id("a card's id")}", fields(details))
        when "move" then say patch("/api/cards/#{id("a card's id")}", "column_id" => id("a column's id"))
        when "comment" then comment("cards", id("a card's id"))
        when "archive" then say post("/api/cards/#{id("a card's id")}/archive", {})
        end
      end

      def run_todo
        details = { "title" => "title", "notes" => "notes", "due" => "due_on" }
        case action("list", "show", "create", "done", "reopen", "update", "comment")
        when "list" then list("/api/projects/#{id("a project's id")}/todos")
        when "show" then show("todos", id("a to-do's id"))
        when "create"
          list = id("a to-do list's id")
          say post("/api/todo_lists/#{list}/todos", { "title" => words("a title") }.merge(fields(details.except("title"))))
        when "done" then say patch("/api/todos/#{id("a to-do's id")}", "completed" => true)
        when "reopen" then say patch("/api/todos/#{id("a to-do's id")}", "completed" => false)
        when "update" then say patch("/api/todos/#{id("a to-do's id")}", fields(details))
        when "comment" then comment("todos", id("a to-do's id"))
        end
      end

      def run_note
        case action("list", "show", "create", "update")
        when "list" then list("/api/projects/#{id("a project's id")}/notes")
        when "show" then show("notes", id("a note's id"))
        when "create"
          project = id("a project's id")
          say post("/api/projects/#{project}/notes", { "title" => words("a title"), "draft" => @options.key?("draft") }.merge(fields("body" => "body")))
        when "update" then say patch("/api/notes/#{id("a note's id")}", fields("title" => "title", "body" => "body"))
        end
      end

      def run_file
        case action("list", "show", "upload", "download")
        when "list" then list("/api/projects/#{id("a project's id")}/files")
        when "show" then say get("/api/files/#{id("a file's id")}")
        when "upload"
          project = id("a project's id")
          paths = @words.slice!(0..)
          raise usage("give a file to upload") if paths.empty?

          say upload("/api/projects/#{project}/files", paths)
        when "download" then download(id("a file's id"))
        end
      end

      def run_events
        after = @options["after"]
        loop do
          wait = @options.key?("follow") ? LONGEST_WAIT : @options["wait"]
          page = parsed(get("/api/events", { "after" => after, "wait" => wait }.compact), @options.key?("follow") ? { "data" => Array } : {})
          if @options.key?("follow")
            page["data"].each { |event| @stdout.puts escaped(JSON.generate(event)) }
            @stdout.flush
            pause(page, after)
          else
            return @stdout.puts(escaped(JSON.pretty_generate(page)))
          end
          after = page["next_cursor"]
        end
      end

      # Ahead of the next look when the server could not hold this one.
      def pause(page, after)
        sleep [ @last_response["Retry-After"].to_i, 1 ].max if @last_response["Retry-After"] || (page["data"].empty? && after.nil?)
      end

      def run_work
        case action("next", "show", "report")
        when "next" then say post("/api/work/next", { "wait" => @options["wait"] }.compact)
        when "show" then say get("/api/work/#{id("the work's id")}")
        when "report"
          work = id("the work's id")
          report = { "claim" => word("its claim"), "status" => word("a status") }.merge(fields("message" => "message"))
          report["exit_status"] = whole("--exit-status", @options["exit-status"]) if @options.key?("exit-status")
          say post("/api/work/#{work}/report", report)
        end
      end

      def run_api
        method = word("a method, like GET").upcase
        raise usage("#{method} is not a method the API takes") unless %w[ GET POST PATCH DELETE ].include?(method)

        path = word("a path, like /api/projects")
        path = "/#{path}" unless path.start_with?("/")
        path = "/api#{path}" unless path.start_with?("/api/")
        say request(method, path, body: (text(@options["data"]) if @options.key?("data")))
      end

      def run_login
        address = @options["url"] || @env["CAIRN_URL"] || ask("Cairn's address, like https://cairn.example.com: ")
        @url = checked_url(address.to_s.strip)
        @token = (@options["token"] || @env["CAIRN_TOKEN"] || ask("Your token (made at #{@url}/connect): ", hidden: true)).to_s.strip
        me = parsed(get("/api/me"), "member" => Hash, "scopes" => Array)
        save_profile(profile_name, "url" => @url, "token" => @token)
        @stdout.puts plain("Signed in to #{@url} as #{me.dig("member", "name")} (#{me["scopes"].join(", ")}).")
      end

      # Each line on stdin is a JSON-RPC message, passed to POST /mcp; the
      # answer is a line on stdout. Nothing else is written to stdout.
      def run_mcp
        account
        @stdin.each_line do |line|
          next if line.strip.empty?

          answer = bridge(line)
          next unless answer

          @stdout.puts answer
          @stdout.flush
        end
      end

      def bridge(line)
        message = JSON.parse(line)
        headers = { "Accept" => "application/json, text/event-stream" }
        headers["MCP-Protocol-Version"] = @protocol_version if @protocol_version
        response = exchange("POST", "/mcp", body: line, headers: headers)
        return if response.body.to_s.strip.empty?

        answer = JSON.parse(utf8(response.body))
        @protocol_version ||= answer.dig("result", "protocolVersion") if answer.is_a?(Hash) && message.is_a?(Hash) && message["method"] == "initialize"
        JSON.generate(answer)
      rescue JSON::ParserError
        rpc_error(message, message ? -32_000 : -32_700, message ? "Cairn's answer was not JSON" : "not JSON")
      rescue Failure => error
        rpc_error(message, -32_000, error.message)
      end

      # A message with no id is a notification and gets no answer.
      def rpc_error(message, code, text)
        return if message.is_a?(Hash) && !message.key?("id")

        JSON.generate("jsonrpc" => "2.0", "id" => (message["id"] if message.is_a?(Hash)), "error" => { "code" => code, "message" => text })
      end

      # --- what they share

      def show(kind, id)
        return say(get("/api/#{kind}/#{id}")) unless @options["markdown"]

        @stdout.puts plain(get("/api/#{kind}/#{id}", "format" => "markdown").body)
      end

      # One page from --cursor on, or with --all every page as one list.
      def list(path)
        query = { "limit" => PAGE, "cursor" => @options["cursor"] }.compact
        return say(get(path, query)) unless @options["all"]

        data = []
        loop do
          page = parsed(get(path, query), "data" => Array)
          data.concat(page["data"])
          break unless page["next_cursor"]

          query["cursor"] = page["next_cursor"]
        end
        @stdout.puts escaped(JSON.pretty_generate("data" => data, "next_cursor" => nil))
      end

      def whole(name, value)
        value.match?(/\A-?\d+\z/) ? Integer(value) : raise(usage("#{name} must be a whole number, not #{value}"))
      end

      def comment(kind, id)
        say post("/api/#{kind}/#{id}/comments", "body" => words("what to say"))
      end

      def download(id)
        response = get("/api/files/#{id}/download")
        return @stdout.binmode.write(response.body) if @options["output"] == "-"

        # The server's name for it, kept to a plain file name in this folder.
        named = @options["output"] || File.basename(plain(parsed(get("/api/files/#{id}"))["filename"]).delete("\n\t").tr("\\", "/")).sub(/\A\.+/, "")
        named = "file-#{id}" if named.empty? || named == "/"
        raise Failure, "#{named} is already here; say where with --output" if !@options["output"] && File.exist?(named)

        File.binwrite(named, response.body)
        @stdout.puts named
      rescue SystemCallError => error
        raise Failure, error.message
      end

      def upload(path, files)
        boundary = "cairn#{rand(36**20).to_s(36)}"
        body = String.new(encoding: Encoding::BINARY)
        files.each do |file|
          name = File.basename(file).gsub(/["\r\n]/, "_")
          body << "--#{boundary}\r\nContent-Disposition: form-data; name=\"files[]\"; filename=\"#{name}\"\r\n".b
          body << "Content-Type: application/octet-stream\r\n\r\n".b << File.binread(file) << "\r\n".b
        end
        body << "--#{boundary}--\r\n".b
        request("POST", path, body: body, headers: { "Content-Type" => "multipart/form-data; boundary=#{boundary}" })
      rescue SystemCallError => error
        raise Failure, error.message
      end

      def say(response)
        body = utf8(response.body)
        @stdout.puts(response["Content-Type"].to_s.include?("json") ? escaped(JSON.pretty_generate(JSON.parse(body))) : plain(body))
      rescue JSON::ParserError
        @stdout.puts plain(body)
      end

      # An answer that must be an object holding these. The parser's own error
      # quotes the answer, so what is said of a bad one is ours.
      def parsed(response, holding = {})
        answer = JSON.parse(utf8(response.body))
        return answer if answer.is_a?(Hash) && holding.all? { |key, type| answer[key].is_a?(type) }

        raise Failure, "Cairn's answer was not what this command expects; is that the address of a Cairn?"
      rescue JSON::ParserError
        raise Failure, "Cairn's answer was not JSON; is that the address of a Cairn?"
      end

      def utf8(text)
        text.to_s.dup.force_encoding("UTF-8").scrub
      end

      # What people wrote in Cairn reaches a terminal, which obeys control
      # characters: text loses them, all but line ends and tabs.
      def plain(text)
        utf8(text).gsub(/[\u0000-\u0008\u000b-\u001f\u007f-\u009f]/, "")
      end

      # JSON has the ones below a space escaped already; the rest are escaped
      # the same way, so nothing is lost.
      def escaped(json)
        json.gsub(/[\u007f-\u009f]/) { |character| format("\\u%04x", character.ord) }
      end

      def get(path, query = {})
        query = query.map { |key, value| "#{escape(key)}=#{escape(value)}" }.join("&")
        request("GET", query.empty? ? path : "#{path}?#{query}")
      end

      def post(path, body)
        request("POST", path, body: JSON.generate(body))
      end

      def patch(path, body)
        raise usage("give something to change") if body.empty?

        request("PATCH", path, body: JSON.generate(body))
      end

      def escape(value)
        require "uri"
        URI.encode_www_form_component(value.to_s)
      end

      # The response, when it went well; otherwise Failure with what Cairn said.
      def request(method, path, body: nil, headers: {})
        response = exchange(method, path, body: body, headers: headers)
        return response if response.code.start_with?("2")

        raise Failure, "#{response.code} #{reason(response)}"
      end

      def reason(response)
        answer = JSON.parse(utf8(response.body))
        error = answer["error"] if answer.is_a?(Hash)
        error.is_a?(Hash) ? error["message"] : error || response.message
      rescue JSON::ParserError
        response.code.start_with?("3") ? "Cairn sent us to #{response["Location"]}; use that address" : response.message
      end

      # One request to Cairn. A redirect is not followed, so the token goes nowhere else.
      def exchange(method, path, body: nil, headers: {})
        require "net/http"
        url, token = account
        http = Net::HTTP.new(url.hostname, url.port)
        http.use_ssl = url.scheme == "https"
        http.open_timeout = http.read_timeout = http.write_timeout = TIMEOUT
        # Asked once: a change sent twice would be made twice.
        http.max_retries = 0
        request = Net::HTTP.const_get(method.capitalize).new("#{url.path.chomp("/")}#{path}", {
          "Authorization" => "Bearer #{token}", "Accept" => "application/json", "User-Agent" => "cairn-cli",
          "Content-Type" => "application/json" }.merge(headers))
        request.body = body if body
        @last_response = http.start { |connection| connection.request(request) }
      rescue SystemCallError, SocketError, IOError, Timeout::Error, OpenSSL::SSL::SSLError, Net::ProtocolError,
        Net::HTTPBadResponse, Net::HTTPHeaderSyntaxError => error
        raise Failure, "could not reach #{url&.hostname || "Cairn"}: #{error.message}"
      end

      # --- who and where

      # The address, as a URI, and the token to use.
      def account
        @account ||= begin
          require "uri"
          saved = (@url ? {} : profiles[profile_name]) || {}
          chosen = @url || @options["url"] || @env["CAIRN_URL"] || saved["url"]
          raise Failure, "no Cairn to talk to: run cairn login, or set CAIRN_URL and CAIRN_TOKEN" if chosen.to_s.empty?

          url = checked_url(chosen)
          token = @token || @options["token"] || @env["CAIRN_TOKEN"] || (saved["token"] if saved["url"] == url)
          raise Failure, "no token for #{url}: run cairn login --url #{url}, or set CAIRN_TOKEN" if token.to_s.empty?
          raise Failure, "that token has characters no token has" unless token.match?(/\A[A-Za-z0-9_]+\z/)

          warn_of_plain_http(URI(url))
          [ URI(url), token ]
        end
      end

      def checked_url(text)
        require "uri"
        url = URI(text.chomp("/"))
        raise URI::InvalidURIError unless url.is_a?(URI::HTTP) && url.hostname && url.userinfo.nil? && url.query.nil? && url.fragment.nil?

        url.to_s
      rescue URI::InvalidURIError
        raise Failure, "#{text} is not an address like https://cairn.example.com"
      end

      def warn_of_plain_http(url)
        return if url.scheme == "https" || %w[ localhost 127.0.0.1 ::1 ].include?(url.hostname)

        @stderr.puts "cairn: warning: #{url.hostname} is not https, so others on the network can read your token"
      end

      def profile_name
        @options["profile"] || @env["CAIRN_PROFILE"] || "default"
      end

      def profiles_path
        config = @env["XDG_CONFIG_HOME"].to_s
        config = File.join(@env["HOME"] || Dir.home, ".config") unless config.start_with?("/")
        File.join(config, "cairn", "profiles.json")
      end

      def profiles
        JSON.parse(File.read(profiles_path))
      rescue Errno::ENOENT
        {}
      rescue JSON::ParserError
        raise Failure, "#{profiles_path} is not readable as JSON"
      end

      # Readable by its owner alone from the moment it exists, and replaced whole.
      def save_profile(name, profile)
        require "fileutils"
        saved = profiles.merge(name => profile)
        FileUtils.mkdir_p(File.dirname(profiles_path), mode: 0o700)
        draft = "#{profiles_path}.#{Process.pid}"
        File.open(draft, File::WRONLY | File::CREAT | File::EXCL, 0o600) { |file| file.write(JSON.pretty_generate(saved), "\n") }
        File.rename(draft, profiles_path)
      rescue SystemCallError => error
        raise Failure, "could not save the token: #{error.message}"
      end

      def ask(question, hidden: false)
        @stderr.print question
        require "io/console"
        return @stdin.gets unless hidden && @stdin.tty?

        @stdin.noecho(&:gets).tap { @stderr.puts }
      end
  end
end
