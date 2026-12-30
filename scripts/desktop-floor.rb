# Fails if any file in the finished desktop app asks for a newer system than the
# oldest one docs/DESKTOP.md names: macOS 15, or Ubuntu 24.04 with its glibc 2.39
# and the C++ library of GCC 14.
require "find"

MACOS = "15.0"
LINUX = { "GLIBC" => "2.39", "GLIBCXX" => "3.4.33", "CXXABI" => "1.3.15" }.freeze
# What a library may ask of glibc 2.39 by name, without a number.
LINUX_NAMES = %w[GLIBC_ABI_DT_RELR GLIBC_PRIVATE].freeze
MACH_O = %w[feedface feedfacf cefaedfe cffaedfe cafebabe cafebabf bebafeca bfbafeca].freeze

def read(*command)
  output = IO.popen(command, "rb", &:read) # Names in it can be in any encoding.
  abort "Cannot inspect #{command.last}" unless $?.success?
  output
end

def newer?(version, oldest) = Gem::Version.new(version) > Gem::Version.new(oldest)

# What the file asks for that is too new, or nil if it is no program or library.
def too_new(file)
  case File.binread(file, 4)&.unpack1("H*")
  when *MACH_O
    return unless read("file", "-b", file).include?("Mach-O") # Java uses the same first bytes.

    loads = read("otool", "-arch", "all", "-l", file)
    versions = loads.scan(/cmd LC_BUILD_VERSION\n.*\n.*\n\s+minos (\S+)/).flatten +
      loads.scan(/cmd LC_VERSION_MIN_MACOSX\n.*\n\s+version (\S+)/).flatten
    return [ "no macOS version" ] if versions.empty?

    versions.uniq.select { |version| newer?(version, MACOS) }.map { |version| "macOS #{version}" }
  when "7f454c46" # ELF
    marks = read("objdump", "-p", file).scan(/^\s+0x\h+ 0x\h+ \d+ (\S+)$/).flatten.uniq
    marks.select do |mark|
      name, version = mark.match(/\A(GLIBC|GLIBCXX|CXXABI)_(\d[\d.]*)\z/)&.captures
      name ? newer?(version, LINUX[name]) : mark.start_with?("GLIBC_") && !LINUX_NAMES.include?(mark)
    end
  end
end

abort "Pass the finished app or its unpacked packages" if ARGV.empty?
ARGV.each do |path|
  checked, errors = 0, []
  Find.find(path, ignore_error: false) do |file|
    next if File.symlink?(file) || !File.file?(file)

    found = too_new(file)
    next unless found

    checked += 1
    errors << "#{file} needs #{found.join(", ")}" if found.any?
  end
  plist = File.join(path, "Contents/Info.plist")
  if File.exist?(plist)
    declared = read("plutil", "-extract", "LSMinimumSystemVersion", "raw", plist).chomp
    errors << "#{plist} names macOS #{declared}, not #{MACOS}" unless declared == MACOS
  end
  puts "#{path}: checked #{checked} native files"
  abort "No native files found in #{path}" if checked.zero?
  abort errors.join("\n") unless errors.empty?
end
