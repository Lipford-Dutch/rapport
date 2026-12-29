require "test_helper"
require "open3"

# The desktop app does not bundle libvips. Without it the app must start, and
# RecordPicturesController sends the original picture.
class BootWithoutLibvipsTest < ActiveSupport::TestCase
  HIDE_LIBVIPS = <<~RUBY
    require "ffi"
    FFI::Library.prepend(Module.new do
      def ffi_lib(*names)
        raise LoadError, "Could not open library 'libvips'" if names.flatten.any? { |name| name.to_s.include?("vips") }
        super
      end
    end)
  RUBY

  test "the app starts without libvips" do
    Dir.mktmpdir do |dir|
      hide = File.join(dir, "hide_libvips.rb")
      File.write(hide, HIDE_LIBVIPS)
      env = { "RUBYOPT" => "-I#{Gem.loaded_specs.fetch("ffi").full_require_paths.join(" -I")} -r#{hide}" }
      out, status = Open3.capture2e(env, Rails.root.join("bin/rails").to_s, "runner", "puts \"vips: \#{ActiveStorage::VIPS_AVAILABLE}\"", chdir: Rails.root.to_s)
      assert status.success?, out
      assert_includes out, "vips: false"
    end
  end
end
