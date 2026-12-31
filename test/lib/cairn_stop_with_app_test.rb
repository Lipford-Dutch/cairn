require "test_helper"
require "net/http"

# Real processes: Puma with config/puma.rb, started by a stand-in for the
# desktop app the way the app starts it (build_server_command in
# desktop/src-tauri/src/main.rs), and with its scheduled jobs' own process.
class StopWithAppTest < ActiveSupport::TestCase
  APP = <<~'RUBY'
    input, KEEP = IO.pipe
    File.write(ENV["SERVER"], spawn(*ARGV, in: input, pgroup: true, %i[out err] => ENV["LOG"]))
    input.close
    sleep
  RUBY
  # /wait is a connector's long wait (Cairn::Work::Waiting), /long a request that
  # takes longer than the scheduled jobs get to stop.
  RACKUP = <<~'RUBY'
    require "concurrent"
    require "cairn/work/waiting"
    sleep ENV["BOOT"].to_f
    run(lambda do |env|
      100.times { Cairn::Work::Waiting.stopping? ? break : sleep(0.25) } if env["PATH_INFO"] == "/wait"
      sleep 13 if env["PATH_INFO"] == "/long"
      [ 200, {}, [ "up" ] ]
    end)
  RUBY
  # config/puma.rb, with scheduled jobs that never stop.
  STUCK_JOBS = <<~RUBY
    Puma::Plugins.register "solid_queue", Class.new(Puma::Plugin) { def start(launcher) = launcher.events.after_stopped { sleep } }
    def self.solid_queue_mode(*) = nil
    instance_eval File.read("config/puma.rb"), File.expand_path("config/puma.rb")
  RUBY

  setup do
    @dir = Dir.mktmpdir
    File.write(path("config.ru"), RACKUP)
    @port = TCPServer.open("127.0.0.1", 0) { |server| server.addr[1] }
  end

  teardown do
    [ @server, @app ].compact.each { |pid| Process.kill(:KILL, pid) if alive?(pid) }
    Process.wait(@app) if @app
    FileUtils.remove_entry(@dir)
  end

  { KILL: "force quit", SEGV: "ended by a crash" }.each do |signal, how|
    test "the server stops when the app is #{how}" do
      start_app
      wait_until("the server to answer") { up? }
      Process.kill(signal, @app)
      wait_until("the server to stop") { !alive?(@server) }
      assert_not alive?(@server)
    end
  end

  test "it does not wait for a connector that is waiting" do
    start_app
    wait_until("the server to answer") { up? }
    waiting = Thread.new { Net::HTTP.get(URI("http://127.0.0.1:#{@port}/wait")) }
    sleep 0.5
    Process.kill(:KILL, @app)
    wait_until("the server to stop", 5) { !alive?(@server) }
    assert_equal "up", waiting.value
  end

  test "a long request is answered before the server stops" do
    start_app
    wait_until("the server to answer") { up? }
    long = Thread.new { Net::HTTP.get(URI("http://127.0.0.1:#{@port}/long")) }
    sleep 0.5
    Process.kill(:KILL, @app)
    assert_equal "up", long.value
    wait_until("the server to stop", 5) { !alive?(@server) }
  end

  test "scheduled jobs that never stop do not keep the server" do
    File.write(path("puma.rb"), STUCK_JOBS)
    start_app({ "SOLID_QUEUE_IN_PUMA" => "1" }, config: path("puma.rb"))
    wait_until("the server to answer") { up? }
    Process.kill(:KILL, @app)
    sleep 5
    assert alive?(@server), "it did not wait for the jobs, which proves nothing"
    wait_until("the server to stop") { !alive?(@server) }
  end

  test "the server stops when the app is killed while it still starts" do
    start_app({ "BOOT" => "2" })
    Process.kill(:KILL, @app)
    wait_until("the server to stop") { !alive?(@server) }
    assert_includes File.read(path("log")), "Listening on", "it was stopped before it had started, which proves nothing"
  end

  # As in a computer that sleeps: nothing of the app runs for a while.
  test "the server goes on while the app stands still" do
    start_app
    wait_until("the server to answer") { up? }
    Process.kill(:STOP, @app)
    sleep 3
    assert up?
    Process.kill(:CONT, @app)
    sleep 0.5
    assert up?
  end

  test "a server that no app started does not read its input" do
    start_app({ "CAIRN_STOP_WITH_APP" => nil })
    wait_until("the server to answer") { up? }
    Process.kill(:KILL, @app)
    sleep 1
    assert up?
  end

  private
    def path(name) = File.join(@dir, name)

    def start_app(env = {}, config: Rails.root.join("config/puma.rb").to_s)
      puma = [ RbConfig.ruby, "-I", Rails.root.join("lib").to_s, "-rbundler/setup", "-rpuma/cli", "-e", "Puma::CLI.new(ARGV).run", "--",
        "-C", config, "-b", "tcp://127.0.0.1:#{@port}", path("config.ru") ]
      env = { "SERVER" => path("server"), "LOG" => path("log"), "CAIRN_DESKTOP" => "1", "CAIRN_STOP_WITH_APP" => "1",
        "SOLID_QUEUE_IN_PUMA" => nil, "PIDFILE" => nil, "PORT" => @port.to_s, "RUBYOPT" => nil }.merge(env)
      @app = spawn(env, RbConfig.ruby, "-e", APP, *puma, chdir: Rails.root.to_s, err: File::NULL)
      wait_until("the app to start the server") { File.size?(path("server")) }
      @server = File.read(path("server")).to_i
    end

    def up?
      Net::HTTP.get(URI("http://127.0.0.1:#{@port}/")) == "up"
    rescue SystemCallError
      false
    end

    # Not one that has ended and is only still in the list.
    def alive?(pid)
      state = `ps -o stat= -p #{pid}`.strip
      state.present? && !state.start_with?("Z")
    end

    def wait_until(what, seconds = 15)
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + seconds
      until yield
        flunk "Waited #{seconds} s for #{what}. #{File.read(path("log")) if File.exist?(path("log"))}" if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
        sleep 0.1
      end
    end
end
