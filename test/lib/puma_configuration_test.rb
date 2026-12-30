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
