# Inspect the app before signing. Ruby and its gems must be portable even on
# machines without the libraries installed on the build runner, and nothing the
# build itself left behind may be shipped.
require "find"

def inspect_binary(*command)
  output = IO.popen(command, &:read)
  abort "Cannot inspect #{command.last}" unless $?.success?
  output
end

# The Linux webview uses the distribution's GTK and WebKit. The portable
# server needs only the base system libraries and zlib (the SQLite gem).
SYSTEM_LIBS = %w[ld-linux-x86-64.so.2 libc.so.6 libm.so.6 libpthread.so.0 libdl.so.2
                 librt.so.1 libutil.so.1 libresolv.so.2 libgcc_s.so.1 libstdc++.so.6 libz.so.1]

# Thin and universal Mach-O headers, in either byte order.
MACH_O = %w[feedface feedfacf cefaedfe cffaedfe cafebabe cafebabf bebafeca bfbafeca]

def external_links(file, root)
  magic = File.binread(file, 4)
  return unless magic

  case magic.unpack1("H*")
  when *MACH_O
    return unless inspect_binary("file", "-b", file).include?("Mach-O")

    loads = inspect_binary("otool", "-arch", "all", "-l", file)
    loads.scan(/^\s+(?:name|path) (.+) \(offset \d+\)$/).flatten.reject do |lib|
      if lib.start_with?("@loader_path/")
        target = File.expand_path(lib.delete_prefix("@loader_path/"), File.dirname(file))
        File.exist?(target) && File.realpath(target).start_with?(root + "/")
      else
        File.expand_path(lib).start_with?("/usr/lib/", "/System/Library/")
      end
    end
  when "7f454c46" # ELF
    loads = inspect_binary("objdump", "-p", file)
    paths = loads.scan(/^\s+(?:RUNPATH|RPATH)\s+(.+)$/).flatten
    needed = loads.scan(/^\s+NEEDED\s+(.+)$/).flatten
    paths + (File.directory?(root) ? needed - SYSTEM_LIBS : needed.grep(%r{/}))
  when /\A4d5a/ # MZ
    # Windows uses DLL names. A drive, UNC or directory path ties an import
    # to a particular machine. This cannot detect missing DLLs imported by
    # bare name. The startup smoke test exercises those loaded by the server.
    tool = Gem.win_platform? ? "llvm-objdump" : "objdump"
    inspect_binary(tool, "-p", file).scan(/DLL Name: (.+)$/).flatten.grep(%r{[:/\\]})
  end
end

abort "Pass a bundle or staged resources directory" if ARGV.empty?
ARGV.each do |path|
  root = File.realpath(path)
  checked = 0
  errors = []
  Find.find(root, ignore_error: false) do |file|
    next if File.symlink?(file) || !File.file?(file)
    links = external_links(file, root)
    next unless links

    checked += 1
    links.each { |lib| errors << "#{file} -> #{lib}" }
  end
  if File.directory?(root)
    app = [ "app", "Contents/Resources/resources/app" ].map { |dir| File.join(root, dir) }.find { |dir| File.directory?(dir) }
    abort "No server app found in #{path}" unless app
    left = Dir.glob("#{app}/{tmp,log,storage}/**/*", File::FNM_DOTMATCH).reject { |file| File.directory?(file) }
    errors.concat(left.map { |file| "Not used by the app: #{file}" })
  end
  puts "#{path}: checked #{checked} native files"
  abort "No native files found in #{path}" if checked.zero?
  abort errors.join("\n") unless errors.empty?
end
