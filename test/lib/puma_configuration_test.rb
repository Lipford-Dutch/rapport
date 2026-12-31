require "test_helper"
require "open3"

class PumaConfigurationTest < ActiveSupport::TestCase
  test "Solid Queue runs in threads on a Ruby without fork" do
    assert_equal "async", queue_mode(fork: false)
  end

  test "Solid Queue keeps a separate process where fork is supported" do
    assert_equal "fork", queue_mode(fork: true)
  end

  test "Puma leaves background jobs alone when the plugin is off" do
    assert_equal "off", queue_mode(fork: false, enabled: false)
  end

  test "only the desktop app's server leaves out the restart file" do
    assert_equal "true", puma("print $LOADED_FEATURES.any?(/tmp_restart/)")
    assert_equal "false", puma("print $LOADED_FEATURES.any?(/tmp_restart/)", { "RAPPORT_STOP_WITH_APP" => "1" })
  end

  test "the desktop server keeps its live-update database to itself until it exits" do
    Dir.mktmpdir do |dir|
      path = File.join(dir, "production_cable.sqlite3")
      SQLite3::Database.open(path) { |db| db.execute_batch("PRAGMA journal_mode=WAL; CREATE TABLE messages(id INTEGER)") }

      env = { "RAILS_ENV" => "production", "RAPPORT_STOP_WITH_APP" => "1", "SOLID_QUEUE_IN_PUMA" => nil }
      code = <<~RUBY
        require "puma"
        require "puma/configuration"
        config = Puma::Configuration.new({}, { config_files: ["config/puma.rb"] }, ENV.to_h)
        config.clamp
        launcher = Struct.new(:events) { def stop = nil }.new(config.events)
        config.plugins.fire_starts(launcher)
        config.events.fire_after_booted!
        GC.start
        puts "ready"
        STDOUT.flush
        STDIN.read
      RUBY
      Open3.popen3(env.merge("RAPPORT_DATA" => dir), RbConfig.ruby, "-rbundler/setup", "-e", code) do |input, output, errors, child|
        assert output.wait_readable(20)
        assert_equal "ready\n", output.gets
        SQLite3::Database.open(path) do |db|
          assert_raises(SQLite3::BusyException) { db.execute("SELECT * FROM messages") }
        end
        input.close
        assert child.value.success?, errors.read
      end
      SQLite3::Database.open(path) { |db| assert_equal 0, db.get_first_value("SELECT count(*) FROM messages") }
    end
  end

  private
    def queue_mode(fork:, enabled: true)
      puma("print config.options[:solid_queue_mode] || :off", { "SOLID_QUEUE_IN_PUMA" => enabled ? "1" : nil }, before: <<~RUBY)
        Process.define_singleton_method(:fork) {} if #{fork}
        Process.singleton_class.undef_method(:fork) if !#{fork} && Process.respond_to?(:fork)
      RUBY
    end

    # Isolate Puma's data-folder lock and the simulated Ruby platform.
    def puma(code, env = {}, before: "")
      Dir.mktmpdir do |dir|
        output, errors, status = Open3.capture3(env.merge("RAPPORT_DATA" => dir), RbConfig.ruby, "-rbundler/setup", "-e", <<~RUBY)
          require "puma"
          require "puma/configuration"
          #{before}
          config = Puma::Configuration.new({}, { config_files: ["config/puma.rb"] }, ENV.to_h)
          config.clamp
          #{code}
        RUBY
        assert status.success?, errors
        output
      end
    end
end
