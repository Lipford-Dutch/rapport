require "fileutils"
require "tempfile"

module Rapport
  class CLI
    # bin/rapport backup and restore, over Rapport::Backup.
    module BackupCommand
      BACKUP_USAGE = <<~TEXT.chomp
        Usage:
          bin/rapport backup <file.tar.gz> [--force]

        Writes a .tar.gz holding a consistent snapshot of the database (safe
        while the app runs), the uploaded files and a manifest with checksums.
        Refuses to replace an existing file unless --force. See docs/DEPLOY.md.
      TEXT
      RESTORE_USAGE = <<~TEXT.chomp
        Usage:
          bin/rapport restore <file.tar.gz> [--force] [--keep-connections]
          bin/rapport restore - [--force] [--keep-connections]     (read the archive from standard input)

        Checks the archive completely, then replaces the database and uploads
        with its contents, runs pending migrations and rebuilds search. Stop the
        app first: a running server is always refused. Refuses to replace
        existing data unless --force, which first writes a safety copy
        (pre-restore-<time>.tar.gz) next to the database.
        Pauses outbound webhooks and connected apps unless you pass --keep-connections.
        Exits 3 if the file is missing, 4 if it is damaged or was changed.
      TEXT

      module_function

      def backup(args, cli)
        path, force = parse(args, cli, BACKUP_USAGE)
        return path if path.is_a?(Integer)

        cli.boot_rails(require_database: false)
        report(cli) do
          manifest = Rapport::Backup::Writer.create(Rapport::Backup::Location.current, path, force: force)
          cli.out.puts "Backed up #{manifest.files.size - 1} uploads and the database " \
            "(schema #{manifest.schema_version}) to #{File.expand_path(path)}"
        end
      end

      def restore(args, cli)
        path, force, keep_connections = parse(args, cli, RESTORE_USAGE)
        return path if path.is_a?(Integer)
        return not_found(cli, path) unless path == "-" || File.file?(path)

        cli.boot_rails(require_database: false)
        location = Rapport::Backup::Location.current
        report(cli) do
          result = with_archive(path, location, cli) do |archive|
            Rapport::Backup::Restorer.restore(
              location, archive,
              force: force, keep_connections: keep_connections,
              app_schema_version: Rapport::Backup::Database.app_schema_version,
              archive_label: (path == "-" ? "standard input" : nil)
            )
          end
          cli.out.puts "Safety copy of the earlier data: #{result.safety_copy}" if result.safety_copy
          cli.out.puts "Outbound webhooks and connected apps paused. Review them under /webhooks and /settings/connected_apps before enabling." unless keep_connections
          RestoreReport.print(result, cli)
          manifest = result.manifest
          cli.out.puts "Restored the backup made #{manifest.created_at.utc.iso8601} " \
            "(rapport #{manifest.app_version}, #{manifest.files.size - 1} uploads)."
        end
      end

      # "-" copies standard input to a file beside the data, removed afterwards.
      def with_archive(path, location, cli)
        return yield(path) unless path == "-"

        FileUtils.mkdir_p(location.data_dir)
        Tempfile.create([ ".restore-input-", ".tar.gz" ], location.data_dir, binmode: true) do |file|
          cli.input.binmode if cli.input.respond_to?(:binmode)
          IO.copy_stream(cli.input, file)
          file.close
          yield file.path
        end
      end

      def parse(args, cli, usage)
        force = false
        keep_connections = false
        parser = OptionParser.new do |o|
          o.on("--keep-connections") { keep_connections = true } if usage == RESTORE_USAGE
          o.on("--force") { force = true }
          o.on("-h", "--help") { return [ cli.show_help(usage), nil ] }
        end
        parser.parse!(args)
        return [ cli.usage_error("give one file", text: usage), nil ] unless args.size == 1

        [ args.first, force, keep_connections ]
      rescue OptionParser::ParseError => e
        [ cli.usage_error(e.message, text: usage), nil ]
      end

      def report(cli)
        yield
        OK
      rescue Rapport::Backup::NotWritable => e
        cli.err.puts e.message
        ERROR
      rescue Rapport::Backup::NotFound => e
        fail_with(cli, e, NOT_FOUND)
      rescue Rapport::Backup::Invalid => e
        fail_with(cli, e, INVALID)
      rescue Rapport::Backup::Refused, SystemCallError => e
        fail_with(cli, e, ERROR)
      end

      def fail_with(cli, error, code)
        cli.err.puts "rapport: #{error.message}"
        code
      end

      def not_found(cli, path)
        cli.err.puts "rapport: no file #{path}"
        NOT_FOUND
      end
    end
  end
end

Rapport::CLI.command "backup", "Back up the database and uploads (backup <file.tar.gz>)", usage: Rapport::CLI::BackupCommand::BACKUP_USAGE, local_only: true do |args, cli|
  Rapport::CLI::BackupCommand.backup(args, cli)
end

Rapport::CLI.command "restore", "Restore a backup (restore <file.tar.gz> [--force])", usage: Rapport::CLI::BackupCommand::RESTORE_USAGE, local_only: true do |args, cli|
  Rapport::CLI::BackupCommand.restore(args, cli)
end
