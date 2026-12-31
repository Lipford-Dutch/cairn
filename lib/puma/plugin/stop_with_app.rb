require "puma/plugin"

# The desktop app holds the other end of this server's standard input
# (build_server_command in desktop/src-tauri/src/main.rs). The system closes it
# when the app ends, however it ends, and the server then stops as it does when
# the app quits. While the computer sleeps it stays open.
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
  end
end
