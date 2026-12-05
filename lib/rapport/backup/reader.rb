require "digest"
require "fileutils"
require "rubygems/package"
require "set"
require "zlib"

module Rapport
  module Backup
    # Reads a backup archive into an empty directory, checking as it goes:
    # manifest first, only regular files with expected names, each member's
    # size and SHA-256 equal to the manifest's, nothing missing or extra.
    class Reader
      CHUNK = 1024 * 1024
      REGULAR = [ "0", "\0", "" ].freeze
      KINDS = { "1" => "a hard link", "2" => "a symlink", "3" => "a device", "4" => "a device",
                "5" => "a directory", "6" => "a FIFO" }.freeze
      MAX_TRAILER = 1024 * 1024

      def self.extract(archive, into, label: nil)
        new(archive, into, label: label).extract
      end

      def initialize(archive, into, label: nil)
        @archive = archive
        @into = into
        @label = label || File.basename(archive)
      end

      def extract
        File.open(@archive, "rb") do |file|
          gzip = Zlib::GzipReader.new(file, external_encoding: Encoding::BINARY)
          manifest = read_members(Gem::Package::TarReader.new(gzip))
          drain(gzip)
          manifest
        end
      rescue Zlib::Error => e
        raise Invalid, "#{@label} is not an intact .tar.gz (#{e.message})"
      rescue Gem::Package::Error, EOFError => e
        raise Invalid, "#{@label} is not a valid tar archive (#{e.message})"
      end

      private
        def read_members(tar)
          manifest = nil
          seen = Set.new
          tar.each do |entry|
            name = checked_name(entry)
            if manifest.nil?
              manifest = read_manifest(entry, name)
            else
              expected = manifest.entry(name)
              raise Invalid, "unexpected member #{name}: not in the manifest" unless expected
              raise Invalid, "member #{name} appears twice" unless seen.add?(name)

              write_member(entry, expected)
            end
          end
          raise Invalid, "the archive is empty" unless manifest

          missing = manifest.files.map(&:path).reject { |path| seen.include?(path) }
          raise Invalid, "the archive is missing #{missing.first}" if missing.any?

          manifest
        end

        def checked_name(entry)
          name = entry.full_name.to_s
          type = entry.header.typeflag.to_s
          raise Invalid, "member #{name} is #{KINDS.fetch(type, "not a regular file")}" unless REGULAR.include?(type)
          raise Invalid, "member #{name} has an absolute path" if name.start_with?("/")
          raise Invalid, "member #{name} reaches outside the archive" if name.split("/").include?("..")
          if File.basename(name).start_with?("._")
            raise Invalid, "unexpected AppleDouble member #{name} from macOS tar; repack with COPYFILE_DISABLE=1 tar ..."
          end
          raise Invalid, "unexpected member #{name}" unless name == MANIFEST || name == DATABASE || Backup.upload_member?(name)

          name
        end

        def read_manifest(entry, name)
          raise Invalid, "the first member is #{name}, expected #{MANIFEST}" unless name == MANIFEST
          raise Invalid, "#{MANIFEST} is too large" if entry.header.size > Manifest::MAX_BYTES

          Manifest.parse(entry.read.to_s)
        end

        def write_member(entry, expected)
          raise Invalid, "member #{expected.path} is #{entry.header.size} bytes, the manifest says #{expected.size}" unless entry.header.size == expected.size

          path = File.join(@into, expected.path)
          FileUtils.mkdir_p(File.dirname(path))
          digest = Digest::SHA256.new
          File.open(path, File::WRONLY | File::CREAT | File::EXCL, 0o600, binmode: true) do |out|
            while (chunk = entry.read(CHUNK))
              digest.update(chunk)
              out.write(chunk)
            end
          end
          raise Invalid, "member #{expected.path} does not match its checksum" unless digest.hexdigest == expected.sha256
        end

        # Reads to the end of the gzip stream so its CRC is checked, and refuses
        # anything appended after it.
        def drain(gzip)
          rest = gzip.read(MAX_TRAILER).to_s
          extra = rest.bytesize >= MAX_TRAILER || rest.count("\0") != rest.bytesize || gzip.unused
          raise Invalid, "the archive has data after its end" if extra

          gzip.finish
        end
    end
  end
end
