require "test_helper"
require "open3"

# scripts/desktop-start.sh with a stand-in for the desktop app and its server.
class DesktopStartTest < ActiveSupport::TestCase
  APP = <<~'RUBY'
    require "socket"
    data, fault = ARGV
    programs = File.join(data, "programs")
    log = File.open(File.join(data, "logs/desktop.log"), "wb").tap { |file| file.sync = true }
    server = TCPServer.new("127.0.0.1", 0)
    File.write(programs, "/opt/Rapport/resources/ruby/bin/ruby\n")
    trap("TERM") { File.delete(programs) unless fault == "left behind"; exit! }
    log.write "caf\xE9\n* Listening on http://127.0.0.1:#{server.addr[1]}\n"
    # What the window asks for.
    log.puts 'Started GET "/"', "Completed 302 Found in 1ms", 'Started GET "/setup"'
    log.puts fault == "error" ? "Completed 500 Internal Server Error in 1ms" : "Completed 200 OK in 1ms"
    loop do
      client = server.accept
      path = client.gets.split[1]
      nil until client.gets.strip.empty?
      status, more, body =
        case path
        when "/" then [ "302 Found", "location: http://127.0.0.1:#{server.addr[1]}/setup\r\n", "" ]
        when "/setup" then [ "200 OK", "", fault == "bare" ? "<p>Hello" : '<link href="/assets/a.css"><script src="/assets/b.js">' ]
        when "/assets/#{fault}" then [ "404 Not Found", "", "" ]
        else [ "200 OK", "", "fine" ]
        end
      client.write "HTTP/1.0 #{status}\r\n#{more}\r\n#{body}"
      client.close
    end
  RUBY

  setup do
    @dir = Dir.mktmpdir
    Dir.mkdir(File.join(@dir, "logs"))
    File.write(File.join(@dir, "app.rb"), APP)
    # The list of programs, as on a system the script does not know.
    File.write(File.join(@dir, "uname"), "#!/bin/sh\necho other\n", perm: 0o755)
    File.write(File.join(@dir, "ps"), "#!/bin/sh\ncat '#{@dir}/programs'\n", perm: 0o755)
  end

  teardown { FileUtils.remove_entry(@dir) }

  test "an app with a working page that stops completely passes" do
    output, status = start
    assert status.success?, output
    assert_match "PASS /setup and the 2 files it names are there", output
    assert_match "PASS nothing of the app is running any more", output
  end

  { "error" => "the page in the window is an error",
    "a.css" => "/assets/a.css answers 404",
    "b.js" => "/assets/b.js answers 404",
    "bare" => "/setup names no style or no script",
    "left behind" => "still running after the app was quit: /opt/Rapport/resources/ruby/bin/ruby" }.each do |fault, says|
    test "it fails when #{says}" do
      output, status = start(fault)
      assert_not status.success?, output
      assert_match "FAIL #{says}", output
    end
  end

  private
    def start(fault = "none")
      env = { "PATH" => "#{@dir}:#{ENV["PATH"]}", "QUIT_SECONDS" => "2" }
      Open3.capture2e(env, "bash", "scripts/desktop-start.sh", @dir, RbConfig.ruby, File.join(@dir, "app.rb"), @dir, fault).then { |output, status| [ output.scrub, status ] }
    end
end
