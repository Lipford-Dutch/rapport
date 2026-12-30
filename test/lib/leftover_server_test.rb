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
    run ->(_env) { [ 200, {}, [ "up" ] ] }
  RUBY

  setup do
    @dir = Dir.mktmpdir
    @data = File.join(File.realpath(@dir), "data")
    Dir.mkdir(@data)
    @started = []
  end

  teardown do
    @started.each do |pid|
      Process.kill(:KILL, pid)
    rescue Errno::ESRCH
      nil
    end
    FileUtils.remove_entry(@dir)
  end

  test "a server stops by itself when its app is killed" do
    app, server = start_server(pipe: true)
    Process.kill(:KILL, read_pid("worker"))
    kill_app(app)
    wait_until("the server to stop") { !alive?(server) }
    assert_not Rapport::ServerLock.held?(@data)
  end

  test "a server left by 0.5.0 is stopped with its workers when its app is gone" do
    app, server = start_server
    kill_app(app)
    worker = read_pid("worker")
    assert alive?(server) && alive?(worker)

    assert_equal :clear, leftover(patience: 1).clear
    assert_not alive?(server)
    assert_not alive?(worker)
    assert_not Rapport::ServerLock.held?(@data)
  end

  test "a server whose app still runs is left alone" do
    _app, server = start_server
    assert_equal :in_use, leftover.clear
    assert alive?(server)
    assert_equal "up", Net::HTTP.get(URI("http://127.0.0.1:#{@port}/"))
  end

  test "a server that is not the app's own is left alone" do
    app, server = start_server
    kill_app(app)
    assert_equal :held, Rapport::LeftoverServer.new(@data, patience: 0).clear
    assert alive?(server)
  end

  test "a number that now belongs to another program stops nothing" do
    other = start(RbConfig.ruby, "-e", "sleep")
    holder = hold_lock
    File.write(lock, "#{other}\tthe web server\n#{holder}\tthe web server\n")
    assert_equal :held, leftover(patience: 0).clear
    assert alive?(other) && alive?(holder)
  end

  test "a server that started after the lock was written is left alone" do
    app, server = start_server
    kill_app(app)
    File.utime(Time.now, Time.now - 60, lock)
    assert_equal :held, leftover(patience: 0).clear
    assert alive?(server)
  end

  test "an MCP server on the folder does not stop the app from starting" do
    mcp = start_mcp
    assert_equal :clear, leftover(patience: 0).clear
    assert alive?(mcp)
  end

  test "a leftover server is stopped and an MCP server beside it is not" do
    app, server = start_server
    mcp = start_mcp
    kill_app(app)
    assert_equal :clear, leftover(patience: 1).clear
    assert_not alive?(server)
    assert_equal({}, ask_mcp("ping"))
    assert alive?(mcp)
  end

  test "a process that only claims to be an MCP server keeps the folder held" do
    holder = hold_lock
    File.write(lock, "#{holder}\tbin/rapport mcp\n")
    assert_equal :held, leftover(patience: 0).clear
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
      "" => :held
    }.each do |rubies, expected|
      checker.define_singleton_method(:run) { |command, *| command.end_with?("powershell.exe") ? rubies : "" }
      assert_equal expected, checker.clear, rubies
    end
  end

  test "without a way to ask the system nothing is stopped" do
    app, server = start_server
    kill_app(app)
    checker = leftover(patience: 0)
    checker.define_singleton_method(:run) { |*| "" }
    assert_equal :held, checker.clear
    assert alive?(server)
  end

  test "a free folder is clear" do
    assert_equal :clear, leftover(patience: 0).clear
  end

  private
    def leftover(patience: 10)
      program = /\A#{Regexp.escape(File.realpath(RbConfig.ruby))}\z/
      Rapport::LeftoverServer.new(@data, program: program, patience: patience)
    end

    def lock = File.join(@data, "server.lock")

    def start(*command)
      spawn(*command).tap { |pid| @started << pid; Process.detach(pid) }
    end

    def start_server(pipe: false)
      @port = Addrinfo.tcp("127.0.0.1", 0).bind { |socket| socket.local_address.ip_port }
      rackup = File.join(@dir, "config.ru")
      File.write(rackup, RACKUP)
      env = {
        "RAPPORT_DATA" => @data, "RAPPORT_STOP_WITH_APP" => pipe ? "1" : nil, "SOLID_QUEUE_IN_PUMA" => nil,
        "PIDFILE" => nil, "PORT" => nil, "LOG" => File.join(@dir, "log"),
        "PID" => File.join(@dir, "server"), "WORKER" => File.join(@dir, "worker")
      }
      app = start(env, RbConfig.ruby, "-e", APP, RbConfig.ruby, "-rbundler/setup", "-e",
        "load Gem.bin_path('puma', 'puma')", "--", "-C", "config/puma.rb", "-b", "tcp://127.0.0.1:#{@port}",
        "-e", "production", rackup)
      wait_until("the server to start") { File.size?(lock) && answers? }
      @started << read_pid("server") << read_pid("worker")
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

    def read_pid(name) = File.read(File.join(@dir, name)).to_i

    def answers?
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
        flunk "Waited for #{what}\n#{File.read(File.join(@dir, "log")) rescue nil}" if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
        sleep 0.05
      end
    end
end
