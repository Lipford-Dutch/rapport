require "json"
require "time"

module Rapport
  module Backup
    # manifest.json: what the archive holds and how to check it. It is read
    # first and every other member must match one of its entries exactly.
    class Manifest
      MAX_BYTES = 16 * 1024 * 1024
      MAX_FILES = 100_000
      MAX_FILE_BYTES = 64 * 1024 * 1024 * 1024
      SHA256 = /\A\h{64}\z/

      Entry = Data.define(:path, :size, :sha256)

      attr_reader :app_version, :schema_version, :created_at, :files

      def self.parse(json)
        data = JSON.parse(json)
        raise Invalid, "manifest.json is not an object" unless data.is_a?(Hash)
        raise Invalid, "manifest.json has format #{data['format'].inspect}, expected #{FORMAT}" unless data["format"] == FORMAT

        files = Array(data["files"]).map { |f| entry_from(f) }
        new(app_version: data["app_version"].to_s, schema_version: Integer(data["schema_version"]),
            created_at: Time.iso8601(data["created_at"].to_s), files: files)
      rescue JSON::ParserError, ArgumentError, TypeError => e
        raise Invalid, "manifest.json cannot be read: #{e.message}"
      end

      def self.entry_from(hash)
        raise Invalid, "manifest.json lists a file that is not an object" unless hash.is_a?(Hash)

        entry = Entry.new(path: hash["path"].to_s, size: hash["size"], sha256: hash["sha256"].to_s)
        valid = (entry.path == DATABASE || Backup.upload_member?(entry.path)) &&
          entry.size.is_a?(Integer) && entry.size.between?(0, MAX_FILE_BYTES) && SHA256.match?(entry.sha256)
        raise Invalid, "manifest.json lists an unexpected file: #{entry.path.inspect}" unless valid

        entry
      end

      def initialize(app_version:, schema_version:, created_at:, files:)
        @app_version = app_version
        @schema_version = schema_version
        @created_at = created_at
        @files = files
        check!
      end

      def entry(path)
        @by_path[path]
      end

      def to_json(*)
        JSON.pretty_generate(
          "format" => FORMAT,
          "app" => "rapport",
          "app_version" => app_version,
          "schema_version" => schema_version,
          "created_at" => created_at.utc.iso8601,
          "files" => files.map { |f| { "path" => f.path, "size" => f.size, "sha256" => f.sha256 } }
        ) + "\n"
      end

      private
        def check!
          raise Invalid, "manifest.json lists more than #{MAX_FILES} files" if files.size > MAX_FILES

          @by_path = files.index_by(&:path)
          raise Invalid, "manifest.json lists a file twice" unless @by_path.size == files.size
          raise Invalid, "manifest.json does not list #{DATABASE}" unless @by_path.key?(DATABASE)
        end
    end
  end
end
