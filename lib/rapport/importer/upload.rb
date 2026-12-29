require "securerandom"
require "fileutils"
require "json"

module Rapport
  module Importer
    # An uploaded CSV held between the steps of the web import, in a folder
    # named by a random token under RAPPORT_DATA/tmp/imports. Only the token
    # goes in the session; a path is never taken from the request. The folder
    # is removed when the import runs or is cancelled, and swept after a day.
    # A request working on an upload holds a shared lock on its CSV, which the
    # sweep respects. The lock follows the folder when claim moves it, and the
    # OS releases it if the process dies, so a dead import is still swept.
    class Upload
      TOKEN_FORMAT = /\A\h{32}\z/
      MAX_AGE = 1.day

      attr_reader :token

      def self.root
        Rapport::DataDir.path("tmp", "imports")
      end

      # Checks the file as CSV (size, encoding, rows) before keeping it.
      def self.store(io, record_type:, filename:)
        raise CsvFile::Error, CsvFile.too_large_message if io.size > CsvFile::MAX_BYTES

        bytes = io.read(CsvFile::MAX_BYTES + 1).to_s
        CsvFile.parse(bytes)
        sweep
        upload = new(SecureRandom.hex(16))
        FileUtils.mkdir_p(upload.dir)
        File.binwrite(upload.csv_path, bytes)
        upload.write_state("record_type" => record_type, "filename" => File.basename(filename.to_s).first(200), "columns" => nil)
        upload
      end

      def self.find(token)
        return nil unless token.is_a?(String) && TOKEN_FORMAT.match?(token)

        upload = new(token)
        File.file?(upload.csv_path) ? upload : nil
      end

      # Yields the upload, kept from the sweep until the block ends, or nil if
      # there is none (any more).
      def self.hold(token)
        csv = find(token)&.open_csv
        csv&.flock(File::LOCK_SH)
        # Look again: a sweep may have removed it while this waited for the lock.
        yield(csv && find(token))
      ensure
        csv&.close
      end

      def self.sweep(now: Time.current)
        return unless root.directory?

        root.children.each do |dir|
          remove_unless_held(dir) if dir.directory? && dir.mtime < now - MAX_AGE
        rescue SystemCallError
          # Another request claimed or removed this upload after we listed it, or
          # its CSV cannot be opened. Cleanup must not fail the sign-in it runs in.
          next
        end
      end

      def self.remove_unless_held(dir)
        csv = dir.join("data.csv")
        return FileUtils.rm_rf(dir) unless csv.file?

        csv.open { |file| FileUtils.rm_rf(dir) if file.flock(File::LOCK_EX | File::LOCK_NB) }
      end
      private_class_method :remove_unless_held

      def initialize(token, dir: nil)
        @token = token
        @dir = dir
      end

      def dir
        @dir || self.class.root.join(token)
      end

      # Atomically moves the upload folder so only one request can run it.
      # Returns a claimed Upload pointing at the moved folder, or nil if
      # another request already claimed or removed it.
      def claim
        target = self.class.root.join("#{token}.claimed")
        File.rename(dir, target)
        self.class.new(token, dir: target)
      rescue Errno::ENOENT, Errno::EEXIST, Errno::ENOTEMPTY
        nil
      end

      def csv_path
        dir.join("data.csv")
      end

      def open_csv
        File.open(csv_path)
      rescue Errno::ENOENT
        nil
      end

      def state
        @state ||= JSON.parse(File.read(dir.join("state.json")))
      end

      def write_state(values)
        @state = values
        File.write(dir.join("state.json"), JSON.generate(values))
      end

      def record_type = state["record_type"]
      def filename = state["filename"]

      def csv
        @csv ||= CsvFile.read(csv_path)
      end

      # The saved mapping, or a guess from the headers before one is saved.
      def mapping
        columns = state["columns"]
        columns ? Mapping.new(record_type, columns) : Mapping.guess(record_type, csv.headers)
      end

      def mapping=(mapping)
        write_state(state.merge("columns" => mapping.columns))
      end

      def destroy
        FileUtils.rm_rf(dir)
      end
    end
  end
end
