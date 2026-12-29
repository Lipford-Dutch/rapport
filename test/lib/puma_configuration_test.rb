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

  private
    # Isolate Puma's data-folder lock and the simulated Ruby platform.
    def queue_mode(fork:, enabled: true)
      Dir.mktmpdir do |dir|
        env = { "RAPPORT_DATA" => dir, "SOLID_QUEUE_IN_PUMA" => enabled ? "1" : nil }
        output, errors, status = Open3.capture3(env, RbConfig.ruby, "-rbundler/setup", "-e", <<~RUBY)
          require "puma"
          require "puma/configuration"
          Process.define_singleton_method(:fork) {} if #{fork}
          Process.singleton_class.undef_method(:fork) if !#{fork} && Process.respond_to?(:fork)
          config = Puma::Configuration.new({}, { config_files: ["config/puma.rb"] }, ENV.to_h)
          config.clamp
          print config.options[:solid_queue_mode] || :off
        RUBY
        assert status.success?, errors
        output
      end
    end
end
