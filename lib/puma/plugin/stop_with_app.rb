require "puma/plugin"

# The desktop app keeps the other end of this server's standard input open. It
# closes when the app ends for any reason, a crash or a force quit included,
# and the server then stops as it does on a normal quit.
Puma::Plugin.create do
  def start(launcher)
    launcher.events.after_booted do
      Thread.new do
        begin
          $stdin.read
        rescue IOError, SystemCallError
          nil
        end
        launcher.stop
      end
    end
  end
end
