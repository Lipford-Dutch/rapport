require "puma/plugin"

# The desktop app keeps the other end of this server's standard input open. It
# closes when the app ends for any reason, a crash or a force quit included,
# and the server then stops as it does on a normal quit.
Puma::Plugin.create do
  # Seconds for the jobs process, once the last request is answered. It gives
  # its jobs 5 (SolidQueue.shutdown_timeout).
  jobs_have = 10

  define_method(:start) do |launcher|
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

    # The Solid Queue plugin waits without end for its process, and that one does
    # not hear a signal that comes while it is still starting: when the app ended
    # as it opened. It stops by itself once this process is gone. This plugin must
    # come before that one in config/puma.rb, so that the time runs before the wait.
    launcher.events.after_stopped do
      Thread.new do
        sleep jobs_have
        exit!
      end
    end
  end
end
