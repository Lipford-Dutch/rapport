require "test_helper"
require "rapport/leftover_server"
require "net/http"

# Real processes: Puma with config/puma.rb, started by a stand-in for the app.
class LeftoverServerTest < ActiveSupport::TestCase
  APP = <<~'RUBY'
    options = { pgroup: true, %i[out err] => ENV["LOG"] }
    options[:in], keep = IO.pipe if ENV["RAPPORT_STOP_WITH_APP"]
    File.write(ENV["PID"], spawn(*ARGV, **options))
    sleep
  RUBY
  # A job worker: forked from Puma, so it inherits the lock, and slow to stop.
  RACKUP = <<~'RUBY'
    File.write(ENV["WORKER"], fork { trap(:TERM, "IGNORE"); trap(:INT, "IGNORE"); sleep })
    run(lambda do |env|
      case env["PATH_INFO"]
      when "/slow" then sleep 3
      when "/live" then LIVE = env["rack.hijack"].call # As Action Cable does.
      when "/endless" then next [ 200, {}, Enumerator.new { |body| loop { body << "x" * 100_000 } } ]
      end
      [ 200, {}, [ "up" ] ]
    end)
  RUBY
  # config/puma.rb with a queue that never ends, and 1 second for it in place of 10.
  DEAF_QUEUE = <<~RUBY
    Puma::Plugins.register "solid_queue", Class.new(Puma::Plugin) {
      def start(launcher)
        launcher.events.after_stopped do
          $queue_told_to_stop = true
          sleep
        end
      end
    }
    Puma::Plugin.class_eval do
      def sleep(*time)
        return super unless time == [ 10 ]
        File.write(ENV.fetch("QUEUE_STATE"), $queue_told_to_stop ? "stopping" : "running")
        super(1)
      end
    end
    def self.solid_queue_mode(*) = nil
    instance_eval File.read("config/puma.rb"), File.expand_path("config/puma.rb")
  RUBY

  setup do
    @dir = Dir.mktmpdir
    @data = File.join(File.realpath(@dir), "data")
    Dir.mkdir(@data)
    @started = []
  end

  teardown do
    @started.each { |pid| stop(pid) }
    # A startup failure can happen after either child starts, before Puma answers.
    %w[server worker].each { |name| stop_child(name) }
    FileUtils.remove_entry(@dir)
  end

  test "a server stops by itself when its app is killed" do
    app, server = start_server(pipe: true)
    stop_child("worker")
    kill_app(app)
    wait_until("the server to stop") { !alive?(server) }
    assert_not Rapport::ServerLock.held?(@data)
  end

  test "it does not wait without end for its jobs process, and answers a request first" do
    app, server = start_server(pipe: true, deaf_queue: true)
    # The app's window had these open: they end with it, or do not count.
    live, download = %w[live endless].map do |path|
      TCPSocket.new("127.0.0.1", @port).tap { |socket| socket.write "GET /#{path} HTTP/1.1\r\nHost: x\r\n\r\n" }
    end
    assert_equal "HTTP/1.1", download.read(8)
    answer = Thread.new { Net::HTTP.get(URI("http://127.0.0.1:#{@port}/slow")) }
    sleep 0.5 # The request has come in.
    kill_app(app)
    download.close
    assert_equal "up", answer.value
    wait_until("the server to stop") { !alive?(server) }
    assert_equal "stopping", File.read(File.join(@dir, "queue-state"))
    assert_equal "", live.read
  end

  test "a server left by 0.5.0 is stopped with its workers when its app is gone" do
    app, server = start_server
    kill_app(app)
    worker = read_pid("worker")
    assert alive?(server) && alive?(worker)

    assert_answer :clear, leftover(patience: 1)
    assert_not alive?(server)
    assert_not alive?(worker)
    assert_not Rapport::ServerLock.held?(@data)
  end

  test "a server whose app still runs is left alone" do
    _app, server = start_server
    assert_answer :in_use, leftover
    assert alive?(server)
    assert_equal "up", Net::HTTP.get(URI("http://127.0.0.1:#{@port}/"))
  end

  test "a server that is not the app's own is left alone" do
    app, server = start_server
    kill_app(app)
    assert_answer :held, Rapport::LeftoverServer.new(@data, patience: 0)
    assert alive?(server)
  end

  test "a number that now belongs to another program stops nothing" do
    other = start(RbConfig.ruby, "-e", "sleep")
    holder = hold_lock
    File.write(lock, "#{other}\tthe web server\n#{holder}\tthe web server\n")
    assert_answer :held, leftover(patience: 0)
    assert alive?(other) && alive?(holder)
  end

  test "a server that started after the lock was written is left alone" do
    app, server = start_server
    kill_app(app)
    File.utime(Time.now, Time.now - 60, lock)
    assert_answer :held, leftover(patience: 0)
    assert alive?(server)
  end

  test "an MCP server on the folder does not stop the app from starting" do
    mcp = start_mcp
    assert_answer :clear, leftover(patience: 0)
    assert alive?(mcp)
  end

  test "a leftover server is stopped and an MCP server beside it is not" do
    app, server = start_server
    mcp = start_mcp
    kill_app(app)
    assert_answer :clear, leftover(patience: 1)
    assert_not alive?(server)
    assert_equal({}, ask_mcp("ping"))
    assert alive?(mcp)
  end

  test "a process that only claims to be an MCP server keeps the folder held" do
    holder = hold_lock
    File.write(lock, "#{holder}\tbin/rapport mcp\n")
    assert_answer :held, leftover(patience: 0)
  end

  test "on Windows only MCP servers make a held folder clear" do
    hold_lock
    mcp = %(12\t"C:\\Ruby\\bin\\ruby.exe" "C:\\rapport\\bin\\rapport" mcp --read-only\n)
    checker = leftover(patience: 0)
    checker.define_singleton_method(:windows?) { true }
    {
      mcp => :clear,
      "#{mcp}34\truby.exe -C config/puma.rb\n" => :held,
      "#{mcp}34\t\n" => :held,
      %(34\truby.exe -C "C:\\rapport mcp \\config\\puma.rb"\n) => :held,
      "" => :held
    }.each do |rubies, expected|
      checker.define_singleton_method(:run) { |command, *| command.end_with?("powershell.exe") ? rubies : "" }
      assert_answer expected, checker
    end
  end

  test "without a way to ask the system nothing is stopped" do
    app, server = start_server
    kill_app(app)
    checker = leftover(patience: 0)
    checker.define_singleton_method(:run) { |*| "" }
    assert_answer :unsure, checker
    assert alive?(server)
  end

  test "a folder let go during the last look is clear" do
    holder = hold_lock
    checker = leftover(patience: 0)
    checker.define_singleton_method(:lock_openers) do
      Process.kill(:KILL, holder) if Rapport::ServerLock.held?(@data_dir)
      sleep 0.05 while Rapport::ServerLock.held?(@data_dir)
      [] # The system named nobody, and meanwhile the other copy was quit.
    end
    assert_answer :clear, checker
  end

  test "what the check saw stays short when a server was stopped and the folder is still held" do
    app, server = start_server
    hold_lock
    kill_app(app)
    checker = leftover(patience: 1)
    assert_answer :held, checker
    assert_not alive?(server)
    assert_operator checker.saw.lines.size, :<, 30, checker.saw
    # The last look begins after 1 s of patience, the 5 s a stopped server gets,
    # and time for one system command that is slow, or hangs until it is stopped.
    # Two that hang are too late; one alone is not noticed here.
    last = checker.saw[/^Look 1, .*^Look \d+, after ([\d.]+) s:/m, 1].to_f
    assert_includes 5...(1 + 5 + Rapport::LeftoverServer::ANSWER_TIME), last, checker.saw
  end

  test "a date that cannot be read is not quoted" do
    script = <<~RUBY
      checker = Rapport::LeftoverServer.new("/nowhere")
      def checker.run(*) = "12 1 S s3cret words that are no date"
      checker.send(:processes)
    RUBY
    output, status = Open3.capture2e(RbConfig.ruby, "-r./lib/rapport/leftover_server", "-e", script)
    assert_not status.success?
    assert_includes output, "The start time ps gave could not be read"
    assert_no_match(/s3cret|no date/, output)
  end

  # Stand-ins for lsof, with the real server of an open app on the folder.
  test "what lsof says about an open app's server decides the answer" do
    _app, server = start_server
    program = File.realpath(RbConfig.ruby)
    answer = ->(holders, runs) { "if echo \"$*\" | grep -q -- ' -p '; then #{runs}; else #{holders}; fi" }
    {
      "exec sleep 20" => :unsure, # no answer in time
      "echo 'lsof: status error' >&2; exit 1" => :unsure,
      "exit 0" => :unsure, # an empty answer
      answer["echo #{server}", "exec sleep 20"] => :unsure, # names the server, not its program
      answer["echo #{server}", "echo n#{program}"] => :in_use, # only the app's own server
      answer["echo #{server}", "echo n/usr/bin/other"] => :held
    }.each do |script, expected|
      stand_in = File.join(@dir, "lsof")
      File.write(stand_in, "#!/bin/sh\n#{script}\n", perm: 0o700)
      checker = leftover(patience: 0)
      checker.define_singleton_method(:linux?) { false }
      stub_const(Rapport::LeftoverServer, :LSOF, stand_in) do
        stub_const(Rapport::LeftoverServer, :ANSWER_TIME, 1) { assert_answer expected, checker, script }
      end
      assert_match(/lsof: exit (none|\d), [\d.]+ s, \d+ lines$/, checker.saw)
      assert alive?(server)
    end
  end

  test "of two apps opened at the same moment one gets a server" do
    both = <<~RUBY
      require "./lib/rapport/leftover_server"
      result = Rapport::LeftoverServer.new(program: %r{#{Regexp.escape(File.realpath(RbConfig.ruby))}}).clear
      exit!({ in_use: 76, held: 75 }[result]) unless result == :clear
      exec(*ARGV)
    RUBY
    10.times do |round|
      outcomes = Array.new(2) do
        env, command = server_command(pipe: true)
        input, keep = IO.pipe
        log = File.join(@dir, "log#{keep.fileno}")
        pid = spawn(env, RbConfig.ruby, "-e", both, *command, in: input, %i[out err] => log)
        @started << pid
        input.close
        { pid: pid, keep: keep, log: log }
      end
      wait_until("one server and one refusal") do
        outcomes.each { |o| o[:status] ||= Process.wait2(o[:pid], Process::WNOHANG)&.last }
        outcomes.one? { |o| o[:status] } && outcomes.one? { |o| !o[:status] && answers?(o[:log]) }
      end
      refused, winner = outcomes.partition { |o| o[:status] }.map(&:first)
      assert_equal Rapport::ServerLock::IN_USE_STATUS, refused[:status].exitstatus, "round #{round}"
      assert_equal [ winner[:pid] ], File.readlines(lock).map(&:to_i) & outcomes.map { |o| o[:pid] }
      outcomes.each { |o| o[:keep].close }
      stop_child("worker")
      Process.wait(winner[:pid])
    end
  end

  test "the command says in one sentence why the app may not start" do
    check = -> { Open3.capture3({ "RAPPORT_DATA" => @data }, RbConfig.ruby, "lib/rapport/leftover_server.rb") }
    output, errors, status = check.call
    assert_equal [ "", "", 0 ], [ output, errors, status.exitstatus ]

    # Nothing named in the lock holds it, so the command waits, then refuses.
    hold_lock
    says = File.join(@dir, "says")
    env = { "RAPPORT_DATA" => @data, "GOC_STEP_SAYS" => says }
    script = [ RbConfig.ruby, "-r./lib/rapport/leftover_server", "-e", <<~RUBY ]
      Rapport::LeftoverServer.prepend(Module.new { def initialize(*) = super(patience: 0) })
      Rapport::LeftoverServer.run!
      print "went on"
    RUBY
    Dir.mktmpdir do |free|
      output, errors, status = Open3.capture3(env.merge("RAPPORT_DATA" => free), *script)
      assert_equal [ "went on", "", 0 ], [ output, errors, status.exitstatus ]
      assert_not File.exist?(says)
    end
    # The shell opens the empty file first and reads the sentence through it.
    File.write(says, "")
    File.open(says) do |shell|
      [ says, nil, "", File.join(@dir, "no", "folder") ].each do |path|
        output, errors, status = Open3.capture3(env.merge("GOC_STEP_SAYS" => path), *script)
        assert_equal [ "#{Rapport::LeftoverServer::HELD}\n", 75 ], [ errors, status.exitstatus ]
        assert_match(/\AThe workspace check looked 1 times in .*held by \d+ \(not named\)/m, output)
      end
      assert_equal Rapport::LeftoverServer::HELD, shell.read
    end
    [ Rapport::LeftoverServer::HELD, Rapport::LeftoverServer::HELD_ON_WINDOWS,
      Rapport::LeftoverServer::UNSURE, Rapport::ServerLock::IN_USE ].each do |sentence|
      assert_match(/\A[^[:cntrl:]]{1,300}\z/, sentence)
    end

    in_use = Class.new(Rapport::LeftoverServer) { def clear = :in_use }
    assert_equal [ 76, "Rapport is already open with this workspace. Use that window, or quit it and then try again here." ],
      in_use.check.first(2)
    unsure = Class.new(Rapport::LeftoverServer) { def clear = :unsure }
    assert_equal [ 77, Rapport::LeftoverServer::UNSURE ], unsure.check.first(2)
  end

  test "a server that starts while another app checks the folder still takes the lock" do
    code = "f = File.open(ARGV[0], 'a'); f.flock(File::LOCK_EX); File.write(ARGV[1], ''); sleep 0.4"
    ready = File.join(@dir, "ready")
    start(RbConfig.ruby, "-e", code, lock, ready)
    wait_until("the check") { File.exist?(ready) }
    start_server
    assert_equal [ read_pid("server") ], File.readlines(lock).map(&:to_i)
  end

  test "what the check saw has no command lines, unless a build's log asks for them" do
    ready = File.join(@dir, "ready")
    code = "f = File.open(ARGV[1], 'a'); f.flock(File::LOCK_SH); File.write(ARGV[2], ''); sleep"
    holder = start(RbConfig.ruby, "-e", code, "s3cret", lock, ready)
    wait_until("the lock") { File.exist?(ready) }
    File.write(lock, "#{holder}\tthe web server\n")

    checker = leftover(patience: 0)
    assert_answer :held, checker
    checker.send(:processes) # Every program on the computer, as when a server is stopped.
    assert_match(/#{holder} of parent \d+, started .*, does not have the title/, checker.saw)
    assert_no_match(/s3cret|LOCK_SH/, checker.saw)
    assert_match(/s3cret/, checker.saw(full: true)[/^  ps: .*#{holder}.*/])
    [ nil, "1" ].each do |full|
      output, = Open3.capture2e({ "RAPPORT_DATA" => @data, "RAPPORT_CHECK_FULL" => full }, RbConfig.ruby,
        "-r./lib/rapport/leftover_server", "-e", <<~RUBY)
          Rapport::LeftoverServer.prepend(Module.new { def initialize(*) = super(patience: 0) })
          Rapport::LeftoverServer.run!
        RUBY
      assert_equal full == "1", output.include?("s3cret"), output
    end
  end

  test "only the desktop build's smoke test asks for the full output" do
    # The app only takes the setting away (its own test shows that).
    named = `git grep -l RAPPORT_CHECK_FULL`.split - [ "test/lib/leftover_server_test.rb" ]
    assert_equal %w[desktop/src-tauri/src/local_server.rs lib/rapport/leftover_server.rb scripts/desktop-smoke.py], named.sort
  end

  test "a free folder is clear" do
    assert_answer :clear, leftover(patience: 0)
  end

  private
    def assert_answer(expected, checker, about = nil)
      answer = checker.clear
      assert_equal expected, answer, [ about, checker.saw(full: true) ].compact.join("\n")
    end

    def leftover(patience: 10)
      program = /\A#{Regexp.escape(File.realpath(RbConfig.ruby))}\z/
      Rapport::LeftoverServer.new(@data, program: program, patience: patience)
    end

    def lock = File.join(@data, "server.lock")

    def start(*command)
      spawn(*command).tap { |pid| @started << pid; Process.detach(pid) }
    end

    def server_command(pipe:, deaf_queue: false)
      rackup = File.join(@dir, "config.ru")
      File.write(rackup, RACKUP)
      config = "config/puma.rb"
      File.write(config = File.join(@dir, "puma.rb"), DEAF_QUEUE) if deaf_queue
      env = {
        "RAPPORT_DATA" => @data, "RAPPORT_STOP_WITH_APP" => pipe ? "1" : nil, "SOLID_QUEUE_IN_PUMA" => deaf_queue ? "1" : nil,
        "QUEUE_STATE" => File.join(@dir, "queue-state"), "PIDFILE" => nil, "PORT" => nil, "LOG" => File.join(@dir, "log"),
        "PID" => File.join(@dir, "server"), "WORKER" => File.join(@dir, "worker")
      }
      [ env, [ RbConfig.ruby, "-rbundler/setup", "-e",
        "load Gem.bin_path('puma', 'puma')", "--", "-C", config, "-b", "tcp://127.0.0.1:0",
        "-e", "production", rackup ] ]
    end

    def start_server(pipe: false, **options)
      env, command = server_command(pipe: pipe, **options)
      app = start(env, RbConfig.ruby, "-e", APP, *command)
      wait_until("the server to start") { File.size?(lock) && answers? }
      [ app, read_pid("server") ]
    end

    # The real command, on its own database in the same folder.
    def start_mcp
      env = { "RAPPORT_DATA" => @data, "RAILS_ENV" => "test", "RAPPORT_LOCAL" => "1" }
      assert system(env, RbConfig.ruby, "bin/rails", "db:prepare", out: File::NULL, err: File::NULL)
      input, @to_mcp = IO.pipe
      @from_mcp, output = IO.pipe
      pid = spawn(env, "bin/rapport", "mcp", in: input, out: output, err: File.join(@dir, "log"))
      @started << pid
      Process.detach(pid)
      [ input, output ].each(&:close)
      assert ask_mcp("initialize", protocolVersion: "2025-06-18", capabilities: {}, clientInfo: { name: "t", version: "1" })
      pid
    end

    def ask_mcp(method, **params)
      @to_mcp.puts({ jsonrpc: "2.0", id: 1, method: method, params: params }.to_json)
      assert @from_mcp.wait_readable(30), File.read(File.join(@dir, "log"))
      JSON.parse(@from_mcp.gets)["result"]
    end

    def kill_app(pid)
      Process.kill(:KILL, pid)
      wait_until("the app to end") { !alive?(pid) }
    end

    def hold_lock
      ready = File.join(@dir, "ready")
      code = "f = File.open(ARGV[0], 'a'); f.flock(File::LOCK_SH); File.write(ARGV[1], ''); sleep"
      start(RbConfig.ruby, "-e", code, lock, ready).tap { wait_until("the lock") { File.exist?(ready) } }
    end

    def read_pid(name) = Integer(File.read(File.join(@dir, name)))

    def stop(pid)
      Process.kill(:KILL, pid)
    rescue Errno::ESRCH
      nil
    end

    def stop_child(name)
      path = File.join(@dir, name)
      return unless File.size?(path)
      stop(read_pid(name))
      File.delete(path)
    end

    # The server chooses its port and says it. One picked here could be another
    # program's by the time the server binds it, and then that one would be asked.
    def answers?(log = File.join(@dir, "log"))
      @port = File.read(log)[%r{Listening on http://127\.0\.0\.1:(\d+)}, 1] or return false
      Net::HTTP.get(URI("http://127.0.0.1:#{@port}/")) == "up"
    rescue SystemCallError, EOFError
      false
    end

    # A killed orphan can stay as a zombie until something collects it.
    def alive?(pid)
      state = IO.popen([ "ps", "-o", "stat=", "-p", pid.to_s ], &:read).strip
      !state.empty? && !state.start_with?("Z")
    end

    def wait_until(what, seconds: 20)
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + seconds
      until yield
        if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
          flunk "Waited for #{what}\n#{Dir.glob(File.join(@dir, "log*")).map { |log| File.read(log) }.join("\n")}"
        end
        sleep 0.05
      end
    end
end
