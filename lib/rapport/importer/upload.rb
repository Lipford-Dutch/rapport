require "securerandom"
require "fileutils"
require "json"

module Rapport
  module Importer
    # An uploaded CSV held between the steps of the web import, in a folder
    # named by a random token under RAPPORT_DATA/tmp/imports. Only the token
    # goes in the session; a path is never taken from the request. The folder
    # is removed when the import runs or is cancelled, and swept after a day.
    # A request working on an upload holds LOCK shared, and a sweep runs only
    # when nobody does. The OS releases it if the process dies, so a dead import
    # is still swept. The file is beside the folders, never in one: Windows does
    # not move or delete a folder while a file in it is open.
    class Upload
      TOKEN_FORMAT = /\A\h{32}\z/
      MAX_AGE = 1.day
      LOCK = "imports.lock"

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
      # there is none (any more) or it has expired. Its age is checked here, once:
      # a sweep may have left it because of someone else's import, and one that
      # expires while the block runs is still in use. In a folder that cannot
      # hold locks the import goes on without one: a sweep there skips too.
      def self.hold(token)
        return yield(nil) unless find(token)

        lock = shared_lock
        # Look again: a sweep may have removed it while this waited for the lock.
        upload = find(token)
        yield (upload unless upload&.expired?)
      ensure
        lock&.close
      end

      # Leaves everything for the next sweep while any upload is in use. Runs
      # at sign-in, so a disk that refuses is logged, once, and never raised.
      def self.sweep(now: Time.current)
        return unless root.directory?

        open_lock { |lock| remove_expired(now) if lock.flock(File::LOCK_EX | File::LOCK_NB) }
      rescue SystemCallError => e
        Rails.logger.warn("Old import uploads in #{root} are not being removed: #{e.message}") unless @sweep_warned
        @sweep_warned = true
      end

      def self.remove_expired(now)
        root.children.each do |dir|
          FileUtils.rm_rf(dir) if dir.directory? && expired?(dir, now)
        rescue Errno::ENOENT
          # Another request cancelled this upload after we listed it.
          next
        end
      end
      private_class_method :remove_expired

      def self.expired?(dir, now = Time.current)
        dir.mtime < now - MAX_AGE
      end

      def self.open_lock(&)
        File.open(root.join(LOCK), File::RDWR | File::CREAT, 0o600, &)
      end
      private_class_method :open_lock

      def self.shared_lock
        lock = open_lock
        lock.flock(File::LOCK_SH)
        lock
      rescue SystemCallError
        lock&.close
        nil
      end
      private_class_method :shared_lock

      def initialize(token, dir: nil)
        @token = token
        @dir = dir
      end

      def dir
        @dir || self.class.root.join(token)
      end

      # True too when another request has just claimed or removed it.
      def expired?
        self.class.expired?(dir)
      rescue Errno::ENOENT
        true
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
