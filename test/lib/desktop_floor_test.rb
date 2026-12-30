require "test_helper"
require "open3"

# scripts/desktop-floor.rb with stand-ins for the programs that read a file.
class DesktopFloorTest < ActiveSupport::TestCase
  ELF = "\x7fELF".b
  MACH_O = "\xcf\xfa\xed\xfe".b

  setup do
    @dir = Dir.mktmpdir
    @app = File.join(@dir, "app")
    Dir.mkdir(@app)
    # Each file to check holds, after its first four bytes, what they print about it.
    tool = "#!/bin/sh\nfor file; do :; done\ntail -c +5 \"$file\"\n"
    { "objdump" => tool, "otool" => tool, "file" => "#!/bin/sh\necho Mach-O 64-bit bundle\n",
      "plutil" => "#!/bin/sh\ncat \"$4\"\n" }.each { |name, script| File.write(File.join(@dir, name), script, perm: 0o755) }
  end

  teardown { FileUtils.remove_entry(@dir) }

  test "files for Ubuntu 24.04 and macOS 15 pass" do
    library "old.so", "GLIBC_2.2.5", "GLIBC_2.39", "GLIBC_ABI_DT_RELR", "GLIBCXX_3.4.33", "CXXABI_1.3.15", "CXXABI_FLOAT128", "OPENSSL_3.0.0"
    bundle "old.bundle", "15.0"
    bundle "older.bundle", "11.0"
    File.write(File.join(@app, "README"), "no program")
    output, status = check
    assert status.success?, output
    assert_match "checked 3 native files", output
  end

  test "each file that needs a newer Linux is named with what it needs" do
    library "fine.so", "GLIBC_2.39"
    library "glibc.so", "GLIBC_2.4", "GLIBC_2.43"
    library "tls.so", "GLIBC_2.39", "GLIBC_ABI_GNU2_TLS"
    library "cxx.so", "GLIBCXX_3.4.34", "CXXABI_1.3.16"
    output, status = check
    assert_not status.success?
    assert_match %r{/glibc\.so needs GLIBC_2\.43$}, output
    assert_match %r{/tls\.so needs GLIBC_ABI_GNU2_TLS$}, output
    assert_match %r{/cxx\.so needs GLIBCXX_3\.4\.34, CXXABI_1\.3\.16$}, output
    assert_no_match(/fine\.so/, output)
  end

  test "a file or an app that names a newer macOS is refused" do
    bundle "new.bundle", "26.0"
    File.binwrite(File.join(@app, "none.bundle"), "#{MACH_O}\n")
    FileUtils.mkdir_p(File.join(@app, "Contents"))
    File.write(File.join(@app, "Contents/Info.plist"), "10.13\n")
    output, status = check
    assert_not status.success?
    assert_match %r{/new\.bundle needs macOS 26\.0$}, output
    assert_match %r{/none\.bundle needs no macOS version$}, output
    assert_match "Info.plist names macOS 10.13, not 15.0", output
  end

  test "a name that is not plain English is read in any language setting" do
    library "naïve.so", "GLIBC_2.39", "naïve"
    output, status = check("LC_ALL" => "C")
    assert status.success?, output
    assert_match "checked 1 native files", output
  end

  test "a folder without any program is refused" do
    output, status = check
    assert_not status.success?
    assert_match "No native files found", output
  end

  private
    def library(name, *marks)
      File.binwrite(File.join(@app, name), "#{ELF}\n" + marks.map { |mark| "    0x0d696914 0x00 05 #{mark}\n" }.join)
    end

    def bundle(name, version)
      File.binwrite(File.join(@app, name), "#{MACH_O}\nLoad command 8\n      cmd LC_BUILD_VERSION\n  cmdsize 32\n platform 1\n    minos #{version}\n      sdk 26.0\n")
    end

    def check(env = {})
      Open3.capture2e({ "PATH" => "#{@dir}:#{ENV["PATH"]}" }.merge(env), RbConfig.ruby, "scripts/desktop-floor.rb", @app)
    end
end
