require "test_helper"
require "json"
require "socket"
require "tmpdir"

# The whole cycle through bin/rapport in child processes against a scratch
# install: back up, change data, restore, and find the earlier data by search.
class BackupCliTest < ActiveSupport::TestCase
  DEADLINE = 120

  setup do
    @dir = Dir.mktmpdir("rapport-backup-cli")
    @env = { "RAILS_ENV" => "test", "RAPPORT_DATA" => File.join(@dir, "data"), "CI" => nil }
  end
  teardown { FileUtils.rm_rf(@dir) }

  # Runs a command with a deadline; the child is always reaped.
  def run_child(*command, stdin: File::NULL)
    out_path = File.join(@dir, "out")
    err_path = File.join(@dir, "err")
    pid = Process.spawn(@env, *command, chdir: Rails.root.to_s, out: out_path, err: err_path, in: stdin, pgroup: true)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + DEADLINE
    status = nil
    until (status = Process.wait2(pid, Process::WNOHANG)&.last)
      flunk "#{command.join(' ')} ran past #{DEADLINE}s" if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
      sleep 0.05
    end
    [ File.read(out_path), File.read(err_path), status.exitstatus ]
  ensure
    if pid && status.nil?
      Process.kill("KILL", -pid) rescue nil
      Process.wait(pid) rescue nil
    end
  end

  def rails_runner(code)
    out, err, code_ = run_child("bin/rails", "runner", code)
    assert_equal 0, code_, err
    out
  end

  def state
    JSON.parse(rails_runner(<<~RUBY).lines.last)
      puts({ hooks: Webhook.order(:id).pluck(:active), contacts: Contact.order(:id).pluck(:first_name), deals: Deal.order(:id).pluck(:name),
             pipelines: Pipeline.order(:key).map { |p| [ p.key, p.pack_name, p.archived_at.present?, p.position ] },
             search: Rapport::Search.query("Quillfeather").map { |r| [ r.record_type, r.title ] } }.to_json)
    RUBY
  end

  test "back up, change, restore with --force, and search finds the earlier data" do
    _out, err, code = run_child("bin/rails", "db:prepare")
    assert_equal 0, code, err
    rails_runner(<<~RUBY)
      owner = User.create!(name: "Owner", email_address: "owner@example.com", password: "secret-pass-1", role: "owner")
      contact = Contact.create!(first_name: "Avery", last_name: "Quillfeather")
      stage = Stage.order(:pipeline_id, :position).first
      Deal.create!(name: "Quillfeather renewal", contact: contact, owner: owner, pipeline: stage.pipeline, stage: stage)
      spare = Pipeline.create!(key: "spare", name: "Spare", pack_name: "general", position: 5)
      spare.make_primary!
      [ true, false ].each do |active|
        Webhook.create!(name: "Example", url: "https://example.org/hook", active: active)
      end
      Pipeline.find_by!(key: "spare").update!(archived_at: Time.utc(2026, 12, 1))
    RUBY
    archive = File.join(@dir, "backup.tar.gz")
    out, err, code = run_child("bin/rapport", "backup", archive)
    assert_equal 0, code, err
    assert_match "to #{archive}", out
    before = state

    rails_runner(<<~RUBY)
      Contact.find_by!(last_name: "Quillfeather").update!(first_name: "Morgan")
      Pipeline.find_by!(key: "spare").update!(archived_at: nil, pack_name: "other")
      deal = Deal.first
      Deal.create!(name: "Second deal", contact: deal.contact, owner: deal.owner, pipeline: deal.pipeline, stage: deal.stage)
    RUBY
    changed = state
    assert_includes changed["contacts"], "Morgan"
    assert_includes before["pipelines"], [ "spare", "general", true, 0 ], "pack_name, archived_at and position are in the backup"

    out, err, code = run_child("bin/rapport", "restore", archive)
    assert_equal [ 1, "" ], [ code, out ]
    assert_match "pass --force", err
    assert_equal changed, state, "a refused restore changes nothing"

    out, err, code = run_child("bin/rapport", "restore", archive, "--force")
    assert_equal 0, code, err
    safety = out[/Safety copy of the earlier data: (\S+)/, 1]
    assert safety && File.file?(safety), out
    restored = state
    assert_equal [ true, false ], before["hooks"]
    assert_equal before.merge("hooks" => [ false, false ]), restored
    assert_includes restored["search"], [ "Contact", "Avery Quillfeather" ]
    refute_includes restored["deals"], "Second deal"

    _out, err, code = run_child("bin/rapport", "restore", "-", "--force", "--keep-connections", stdin: safety)
    assert_equal 0, code, err
    assert_equal changed, state, "the safety copy, read from standard input, brings back the data it saved"
    assert_empty Dir.glob(".restore-*", base: @env["RAPPORT_DATA"])
  end

  test "exit codes: missing file 3, bad archive 4, usage 2" do
    assert_equal 3, run_child("bin/rapport", "restore", File.join(@dir, "missing.tar.gz")).last
    File.write(File.join(@dir, "bad.tar.gz"), "not a backup")
    _out, err, code = run_child("bin/rapport", "restore", File.join(@dir, "bad.tar.gz"), "--force")
    assert_equal 4, code, err

    _out, err, code = run_child("bin/rapport", "restore", "-", "--force", stdin: File.join(@dir, "bad.tar.gz"))
    assert_equal 4, code, err
    assert_match "standard input is not an intact .tar.gz", err
    assert_no_match(/\.restore-input-/, err)

    assert_equal 2, run_child("bin/rapport", "backup").last
  end

  test "a live server blocks restore on its data folder, not on another" do
    _out, err, code = run_child("bin/rails", "db:prepare")
    assert_equal 0, code, err
    archive = File.join(@dir, "live.tar.gz")
    _out, err, code = run_child("bin/rapport", "backup", archive)
    assert_equal 0, code, err

    port = TCPServer.open("127.0.0.1", 0) { |s| s.addr[1] }
    pid = Process.spawn(
      @env,
      "bin/rails", "server", "-b", "127.0.0.1", "-p", port.to_s, "-P", File.join(@dir, "custom.pid"),
      chdir: Rails.root.to_s,
      out: File.join(@dir, "srv.out"),
      err: File.join(@dir, "srv.err"),
      in: File::NULL,
      pgroup: true
    )
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 30
    until Rapport::ServerLock.held?(@env["RAPPORT_DATA"])
      flunk "server did not acquire server.lock:\n#{File.read(File.join(@dir, 'srv.err'))}" if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
      sleep 0.1
    end

    # Refused on the same data folder, even with a custom pid file and --force
    _out, err, code = run_child("bin/rapport", "restore", archive, "--force")
    assert_equal 1, code, err
    assert_match @env["RAPPORT_DATA"], err
    assert_match "stop it first", err

    # Allowed on a different data folder while the server still runs
    other_env = @env.merge("RAPPORT_DATA" => File.join(@dir, "other_data"))
    out_path = File.join(@dir, "other.out")
    err_path = File.join(@dir, "other.err")
    other_pid = Process.spawn(other_env, "bin/rapport", "restore", archive, chdir: Rails.root.to_s, out: out_path, err: err_path, in: File::NULL)
    _, status = Process.wait2(other_pid)
    assert_equal 0, status.exitstatus, File.read(err_path)
  ensure
    if pid
      Process.kill("TERM", -pid) rescue nil
      Process.wait(pid) rescue nil
    end
  end

  test "a failure from the file system is a sentence, not a backtrace" do
    rails_runner("ActiveRecord::Tasks::DatabaseTasks.prepare_all")
    out, err, code = run_child("bin/rapport", "backup", @dir, "--force")
    assert_equal 1, code, out + err
    assert_match(/^rapport: .*is a directory; give/, err)
    assert_no_match(/\.rb:\d+:in /, err)

    locked = File.join(@dir, "locked")
    Dir.mkdir(locked, 0o555)
    out, err, code = run_child("bin/rapport", "backup", File.join(locked, "b.tar.gz"))
    assert_equal 1, code, out + err
    assert_match(/^rapport: /, err)
    assert_no_match(/\.rb:\d+:in /, err)
  ensure
    File.chmod(0o755, locked) if locked && File.directory?(locked)
  end
end
