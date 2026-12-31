require "puma/plugin"

# The desktop app holds the other end of this server's standard input
# (build_server_command in desktop/src-tauri/src/main.rs). The system closes it
# when the app ends, however it ends, and the server then stops as it does when
# the app quits. While the computer sleeps it stays open.
#
# Puma answers the requests it has first, however long they take: one may be
# half way through storing files. Then it waits for the scheduled jobs' process,
# which does not hear that it should stop while it is still starting. That may
# not keep the server, so it ends without it after 10 seconds. Once Puma is gone,
# that process stops by itself.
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
      end
    end

    # Called once the last request is answered.
    launcher.events.after_stopped do
      Thread.new do
        sleep 10
        exit!
      end
    end
  end
end
