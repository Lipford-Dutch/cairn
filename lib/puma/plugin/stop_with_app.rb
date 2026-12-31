require "puma/plugin"

# The desktop app holds the other end of this server's standard input
# (build_server_command in desktop/src-tauri/src/main.rs). The system closes it
# when the app ends, however it ends, and the server then stops as it does when
# the app quits. While the computer sleeps it stays open.
#
# Puma then waits for the scheduled jobs' process, which does not hear that it
# should stop while it is still starting, and for the last request. Neither may
# keep the server, so it ends without them after as long as the app gives it
# (GRACEFUL_STOP_TIMEOUT in main.rs). Once Puma is gone, that process stops.
Puma::Plugin.create do
  def start(launcher)
    launcher.events.after_booted do
      Thread.new do
        begin
          $stdin.read
        rescue IOError, SystemCallError
          nil # as good as closed
        end
        Cairn::Work::Waiting.stop!
        launcher.stop
        sleep 10
        exit!
      end
    end
  end
end
