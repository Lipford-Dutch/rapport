module Rapport
  # Backup and restore of one install: a .tar.gz holding a consistent snapshot
  # of the primary database, the uploaded files and a manifest with checksums.
  # Cache, queue and cable databases are left out; they are rebuilt empty.
  # See Writer, Reader, Restorer and docs/DEPLOY.md.
  module Backup
    FORMAT = 1
    MANIFEST = "manifest.json".freeze
    DATABASE = "db/primary.sqlite3".freeze
    # Active Storage keeps a blob at <root>/ab/cd/abcd...; variants are rebuilt.
    UPLOAD = %r{\Auploads/(?<a>[0-9a-z]{2})/(?<b>[0-9a-z]{2})/(?<key>[0-9a-z]{4,64})\z}

    # Exit 4: the archive is not a backup this command wrote, or it was changed.
    class Invalid < StandardError; end
    # Exit 1: a valid request this command will not carry out as asked.
    class Refused < StandardError; end
    # The folder for the backup cannot be written to; the message stands alone.
    class NotWritable < Refused; end
    # Exit 3: the file named does not exist.
    class NotFound < StandardError; end

    module_function

    def upload_member?(name)
      match = UPLOAD.match(name)
      match && match[:key].start_with?(match[:a] + match[:b])
    end
  end
end
