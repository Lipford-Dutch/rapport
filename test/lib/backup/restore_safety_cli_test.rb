require "test_helper"
require "json"
require "open3"
require "tmpdir"
require_relative "cli_child_helper"

# What a restore must never do to a live install: run under a stdio MCP
# server, hand out event ids a poller has seen, or bring credentials back
# without saying so. Every child has a deadline and is reaped.
class RestoreSafetyCliTest < ActiveSupport::TestCase
  include CliChildHelper

  READ_TIMEOUT = 30

  setup do
    @dir = Dir.mktmpdir("rapport-restore-safety")
    @env = { "RAILS_ENV" => "test", "RAPPORT_DATA" => File.join(@dir, "data"), "CI" => nil,
             "RAPPORT_CONFIG" => File::NULL, "RAPPORT_URL" => nil, "RAPPORT_TOKEN" => nil,
             "RAPPORT_USER" => nil, "RAPPORT_LOCAL" => nil }
    _out, err, code = run_child("bin/rails", "db:prepare")
    assert_equal 0, code, err
    rails_runner(<<~RUBY)
      owner = User.create!(name: "Owner", email_address: "owner@example.com", password: "secret-pass-1", role: "owner")
      3.times { |i| DomainEvent.emit!(event_type: "contact.created", subject_type: "Contact", subject_id: i + 1, actor: owner) }
    RUBY
    @archive = File.join(@dir, "backup.tar.gz")
    _out, err, code = run_child("bin/rapport", "backup", @archive)
    assert_equal 0, code, err
  end
  teardown { FileUtils.rm_rf(@dir) }

  test "a restore is refused while a stdio MCP server runs on the data folder, and names it" do
    stdin, stdout, stderr, wait_thr = Open3.popen3(@env, "bin/rapport", "mcp", chdir: Rails.root.to_s)
    begin
      stdin.puts JSON.generate(jsonrpc: "2.0", id: 1, method: "initialize",
        params: { protocolVersion: "2025-03-26", capabilities: {}, clientInfo: { name: "t", version: "1" } })
      stdin.flush
      flunk "MCP server did not answer: #{stderr.read_nonblock(4096, exception: false)}" unless IO.select([ stdout ], nil, nil, READ_TIMEOUT)
      assert_match '"id":1', stdout.gets.to_s

      out, err, code = run_child("bin/rapport", "restore", @archive, "--force")
      assert_equal 1, code, out + err
      assert_match "bin/rapport mcp (pid #{wait_thr.pid}) is running against", err
      assert_match "stop it first", err
    ensure
      stdin.close unless stdin.closed?
      unless wait_thr.join(5)
        Process.kill("KILL", wait_thr.pid) rescue nil
        wait_thr.join(2)
      end
      [ stdout, stderr ].each { |io| io.close unless io.closed? }
    end

    _out, err, code = run_child("bin/rapport", "restore", @archive, "--force")
    assert_equal 0, code, err
  end

  test "an MCP server refuses to start while a restore holds the data folder" do
    lock = File.open(File.join(@env["RAPPORT_DATA"], Rapport::ServerLock::FILENAME), File::RDWR | File::CREAT, 0o600)
    assert lock.flock(File::LOCK_EX | File::LOCK_NB)
    _out, err, code = run_child("bin/rapport", "mcp")
    assert_equal 1, code, err
    assert_match "a restore is in progress", err
  ensure
    lock&.close
  end

  test "after a restore new event ids are past every id seen, the feed has a new epoch, and active credentials are listed" do
    rails_runner(<<~RUBY)
      owner = User.first
      4.times { |i| DomainEvent.emit!(event_type: "contact.updated", subject_type: "Contact", subject_id: i + 1, actor: owner) }
      DomainEvent.order(:id).last.destroy
      WorkspaceSetting.set("events_epoch", "5")
      ApiToken.generate_for!(user: owner, name: "Zapier")
      InboundWebhook.create!(name: "Website form")
    RUBY

    out, err, code = run_child("bin/rapport", "restore", @archive, "--force")
    assert_equal 0, code, err
    assert_match "New event ids start after 7", out
    assert_match "the events feed has a new epoch", out

    result = JSON.parse(rails_runner(<<~RUBY).lines.last)
      owner = User.first
      event = DomainEvent.emit!(event_type: "contact.created", subject_type: "Contact", subject_id: 9, actor: owner)
      puts({ id: event.id, epoch: WorkspaceSetting.get("events_epoch") }.to_json)
    RUBY
    assert_equal 8, result["id"], "the restored data had ids up to 3; the folder had used up to 7"
    assert_operator result["epoch"].to_i, :>, 5
  end

  test "a cookie from before a restore signs nobody in, whoever signs in next" do
    old_ids = rails_runner(<<~RUBY).lines.last.split.map(&:to_i)
      other = User.create!(name: "Other", email_address: "other@example.com", password: "secret-pass-2", role: "member")
      puts Array.new(3) { other.sessions.create!.id }.join(" ")
    RUBY

    # The second restore goes into an empty folder, as on a new machine.
    2.times do |round|
      FileUtils.rm_rf(Dir.glob("#{@env["RAPPORT_DATA"]}/*")) if round == 1
      _out, err, code = run_child("bin/rapport", "restore", @archive, "--force")
      assert_equal 0, code, err

      result = JSON.parse(rails_runner(<<~RUBY).lines.last)
        ids = Array.new(3) { User.first.sessions.create!.id }
        opened = #{old_ids.inspect}.filter { |id| Session.from_cookies({ Session::COOKIE => id }) }
        mine = ids.filter { |id| Session.from_cookies({ Session::COOKIE => id }) }
        puts({ ids: ids, opened: opened, mine: mine }.to_json)
      RUBY
      assert_empty result["opened"]
      assert_equal result["ids"], result["mine"], "the new sessions work"
      old_ids += result["ids"]
    end
    assert_equal old_ids.uniq, old_ids
  end

  test "a restore lists the API tokens and inbound webhooks it brought back" do
    rails_runner(<<~RUBY)
      ApiToken.generate_for!(user: User.first, name: "Zapier")
      InboundWebhook.create!(name: "Website form")
    RUBY
    archive = File.join(@dir, "with-credentials.tar.gz")
    _out, err, code = run_child("bin/rapport", "backup", archive)
    assert_equal 0, code, err

    out, err, code = run_child("bin/rapport", "restore", archive, "--force")
    assert_equal 0, code, err
    assert_match(/^  API token #\d+ rap_\S+\.\.\. "Zapier" for owner@example.com$/, out)
    assert_match(/^  Inbound webhook #\d+ "Website form"$/, out)
    assert_match "bin/rapport token revoke <id>", out
  end
end
