require "open3"
require "time"
require "timeout"
require_relative "data_dir"
require_relative "server_lock"

module Rapport
  # A desktop app runs this file before it prepares the database or starts its
  # server, so that a data folder never gets a second one:
  #
  #   RAPPORT_DATA=<data folder> ruby lib/rapport/leftover_server.rb
  #
  # Another Ruby script calls LeftoverServer.run! and goes on if it returns.
  #
  # Exit status 0: go on. 75 or 76: start nothing and show the one sentence on
  # standard error. Anything else: the check failed, so start nothing either.
  # When GOC_STEP_SAYS names a file, the sentence is also written into it. The
  # shared desktop kit keeps that file open, so it must not be replaced.
  #
  # A desktop server can outlive its app: one from before 0.5.1 keeps running
  # after the app is killed, and a later one needs a moment to stop. server.lock
  # stays held until the server and its job workers are gone, because the workers
  # inherit it.
  #
  # A server is stopped only when the system confirms all of this: it holds this
  # folder's lock and is named in it as the web server, it is the app's own Ruby
  # running Puma, it started before the lock was last written, and its app is
  # gone. In every other case nothing is stopped and the folder counts as held.
  # Windows offers no such proof here, so there it only waits.
  #
  # An MCP server (bin/rapport mcp) shares the lock and may run beside a web
  # server, so a folder that only MCP servers hold is clear.
  class LeftoverServer
    PROGRAM = %r{/resources/ruby/bin/ruby\z}
    TITLE = %r{\Apuma \d[\w.]* \(tcp://127\.0\.0\.1:\d+\)}
    MCP = %r{(\A|[\s/\\"])rapport"? mcp(\s|\z)}
    # By full path: the search path may not have them.
    LSOF = "/usr/sbin/lsof"
    POWERSHELL = "#{ENV["SYSTEMROOT"]}/System32/WindowsPowerShell/v1.0/powershell.exe"
    WINDOWS_RUBIES = <<~POWERSHELL.freeze
      $ErrorActionPreference = "Stop"
      Get-CimInstance Win32_Process -Filter "Name LIKE 'ruby%'" |
        ForEach-Object { "{0}`t{1}" -f $_.ProcessId, $_.CommandLine }
    POWERSHELL
    HELD = "Rapport's server from an earlier run is still using this workspace. " \
      "Restart the computer, then open Rapport again."
    # Windows cannot always tell an earlier server from an MCP server.
    HELD_ON_WINDOWS = "Something else is using this workspace: Rapport's server from an earlier run, or an " \
      "assistant connected to it. Close the assistant's connection or restart the computer, then open Rapport again."
    HELD_STATUS = 75

    Info = Struct.new(:pid, :parent, :started, :title)

    # The exit status and the sentence for the person.
    def self.check
      case new.clear
      when :clear then [ 0, nil ]
      when :in_use then [ ServerLock::IN_USE_STATUS, ServerLock::IN_USE ]
      else [ HELD_STATUS, Gem.win_platform? ? HELD_ON_WINDOWS : HELD ]
      end
    end

    # The whole command, for this file and for another script: returns when the
    # way is clear, and otherwise says why not and exits with the status.
    def self.run!
      status, sentence = check
      return if status.zero?

      $stderr.puts sentence
      begin
        File.write(ENV["GOC_STEP_SAYS"], sentence) unless ENV["GOC_STEP_SAYS"].to_s.empty?
      rescue SystemCallError
        nil
      end
      exit status
    end

    def initialize(data_dir = DataDir.path, program: PROGRAM, patience: 15)
      @data_dir, @program, @patience = data_dir, program, patience
    end

    # :clear when a server may start, :in_use when another copy of the app is
    # running one, :held when something else holds the folder.
    def clear
      old = []
      # Looked at again each time: a server that has just started is not yet
      # named in the lock.
      done = wait(@patience) do
        next true if gone?(old) && clear?

        servers = web_servers
        return :in_use if servers.any? { |server| !app_gone?(server) }

        (servers - old).each do |server|
          old.push(server, *descendants(server.pid))
          signal(:TERM, server)
        end
        false
      end
      return :clear if done
      return :held if old.empty?

      old.each { |info| signal(:KILL, info) }
      wait(5) { gone?(old) && clear? } ? :clear : :held
    end

    private
      def clear? = !ServerLock.held?(@data_dir) || only_mcp?

      def only_mcp?
        return only_mcp_on_windows? if windows?

        pids = lock_openers
        pids.any? && pids.all? { |pid| roles[pid] == "bin/rapport mcp" && process(pid)&.title&.match?(MCP) }
      end

      # Windows neither lets a process add its line to a locked file nor says
      # who has it open. If every Ruby on the computer is an MCP server, no web
      # server holds the lock. One whose command cannot be read is not.
      def only_mcp_on_windows?
        rubies = run(POWERSHELL, "-NoProfile", "-NonInteractive", "-Command", WINDOWS_RUBIES)
          .lines(chomp: true).map { |line| line.split("\t", 2) }
          .reject { |pid, _| pid.to_i == Process.pid }
        rubies.any? && rubies.all? { |_, command| command.to_s.match?(MCP) && !command.match?(/puma/i) }
      end

      def web_servers
        written = File.mtime(ServerLock.path(@data_dir))
        lock_openers.filter_map do |pid|
          next unless roles[pid] == "the web server"

          info = process(pid)
          # ps gives whole seconds, and Linux works them out from the boot time.
          info if info&.title&.match?(TITLE) && info.started <= written + 2 && program(pid)&.match?(@program)
        end
      rescue Errno::ENOENT
        []
      end

      # The last line wins: a number can have been used before.
      def roles
        File.readlines(ServerLock.path(@data_dir), chomp: true).to_h do |line|
          pid, what = line.split("\t", 2)
          [ pid.to_i, what ]
        end
      rescue SystemCallError
        {}
      end

      # Orphans go to process 1, or on Linux to the person's own systemd.
      def app_gone?(server)
        server.parent == 1 || (linux? && File.read("/proc/#{server.parent}/comm").chomp == "systemd")
      rescue SystemCallError
        false
      end

      def descendants(pid)
        children = processes.select { |info| info.parent == pid }
        children.flat_map { |child| [ child, *descendants(child.pid) ] }
      end

      def gone?(infos) = infos.none? { |info| same?(info) }

      def same?(info) = process(info.pid)&.started == info.started

      def signal(name, info)
        Process.kill(name, info.pid) if same?(info)
      rescue Errno::ESRCH, Errno::EPERM
        nil
      end

      def process(pid) = processes("-p", pid.to_s).first

      def processes(*which)
        which = [ "-ax" ] if which.empty?
        run("ps", "-ww", *which, "-o", "pid=,ppid=,stat=,lstart=,command=").lines.filter_map do |line|
          pid, parent, state, *started, title = line.strip.split(/\s+/, 9)
          Info.new(pid.to_i, parent.to_i, Time.parse(started.join(" ")), title.to_s) unless state.start_with?("Z")
        end
      end

      def program(pid)
        return File.readlink("/proc/#{pid}/exe") if linux?

        run(LSOF, "-nP", "-a", "-p", pid.to_s, "-d", "txt", "-Fn").lines(chomp: true)
          .find { |line| line.start_with?("n") }&.delete_prefix("n")
      rescue SystemCallError
        nil
      end

      def lock_openers
        path = ServerLock.path(@data_dir)
        return run(LSOF, "-nP", "-t", "--", path).split.map(&:to_i) unless linux?

        Dir.glob("/proc/[0-9]*/fd/*").filter_map do |fd|
          fd.split("/")[2].to_i if File.readlink(fd) == path
        rescue SystemCallError
          nil
        end.uniq
      end

      def windows? = Gem.win_platform?

      def linux? = RUBY_PLATFORM.include?("linux")

      # Empty when the program is missing (Windows) or does not answer.
      def run(*command)
        Open3.popen2({ "LC_ALL" => "C" }, *command, err: File::NULL) do |input, output, thread|
          input.close
          Timeout.timeout(10) { output.read }
        rescue Timeout::Error
          Process.kill(:KILL, thread.pid)
          ""
        end
      rescue SystemCallError
        ""
      end

      def wait(seconds)
        deadline = now + seconds
        until (done = yield) || now > deadline
          sleep 0.2
        end
        done
      end

      def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end
end

Rapport::LeftoverServer.run! if $PROGRAM_NAME == __FILE__
