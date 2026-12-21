require "io/console"
require "json"
require "optparse"
require_relative "version"

module Rapport
  # The bin/rapport dispatcher. Each command lives in its own file under
  # lib/rapport/cli/ and registers with CLI.command(name, summary) { |args, cli| ... }.
  # Commands that need the database call cli.boot_rails; `version` and `help` do not.
  class CLI
    OK = 0
    ERROR = 1
    USAGE = 2
    NOT_FOUND = 3
    INVALID = 4
    AUTH_ERROR = 5

    class MissingDatabase < StandardError; end

    Command = Struct.new(:name, :summary, :usage, :local_only, :action)
    HELP_FLAGS = %w[-h --help].freeze

    COMMANDS = {}

    # usage: the command's own help, printed for -h or --help anywhere on its line.
    # local_only: works on the local data folder alone, so it refuses to run
    # while the command line is pointed at a server (LocalMode).
    def self.command(name, summary, usage: nil, local_only: false, &action)
      COMMANDS[name] = Command.new(name, summary, usage, local_only, action)
    end

    attr_reader :out, :err, :input, :env

    def initialize(out: $stdout, err: $stderr, input: $stdin, env: ENV)
      @out = out
      @err = err
      @input = input
      @env = env
    end

    def cli_config
      @cli_config ||= Config.new(env: env)
    end

    def remote_config(profile: nil)
      cli_config.resolve_remote(profile: profile)
    end

    def remote?(profile: nil)
      !remote_config(profile: profile).nil?
    end

    def remote_client(profile: nil)
      cfg = remote_config(profile: profile)
      raise Config::OriginMismatchError, "No remote server configured" unless cfg

      RemoteClient.new(base_url: cfg[:url], token: cfg[:token])
    end

    def run(argv)
      name, *args = argv
      name = "help" if %w[-h --help].include?(name)
      name = "version" if %w[-v --version].include?(name)

      command = COMMANDS[name]
      return usage_error(name ? "unknown command: #{name}" : nil) unless command

      # Only as the first option on the line: after another option, -h may be
      # that option's value (--reason -h).
      if command.usage && HELP_FLAGS.include?(args.find { |arg| arg.start_with?("-") })
        out.puts command.usage
        return OK
      end

      if command.local_only
        refused = LocalMode.check(command.name, self)
        return refused if refused
      end

      command.action.call(args, self)
    rescue MissingDatabase => e
      err.puts "rapport: #{e.message}"
      ERROR
    rescue Config::OriginMismatchError, RemoteClient::AuthError => e
      err.puts "rapport: #{e.message}"
      AUTH_ERROR
    rescue RemoteClient::NotFoundError => e
      err.puts "rapport: #{e.message}"
      NOT_FOUND
    rescue RemoteClient::ValidationError => e
      if e.errors.any?
        e.errors.each { |msg| err.puts "rapport: #{msg}" }
      else
        err.puts "rapport: #{e.message}"
      end
      INVALID
    rescue RemoteClient::Error => e
      err.puts "rapport: #{e.message}"
      ERROR
    end

    MODES = <<~TEXT.chomp
      Local and remote: with no login, every command works on the local data
      folder (RAPPORT_DATA, else storage/). After `bin/rapport login` (or with
      RAPPORT_URL and RAPPORT_TOKEN) record commands go to that server instead,
      and the commands marked * refuse, since they work only on the local data
      folder: run them with RAPPORT_LOCAL=1, or `bin/rapport logout` first.
    TEXT

    def usage
      width = COMMANDS.keys.map(&:length).max || 0
      lines = COMMANDS.values.sort_by(&:name).map do |c|
        "  #{c.name.ljust(width)} #{c.local_only ? '*' : ' '} #{c.summary}"
      end
      [ "Usage: bin/rapport <command> [options]", "", MODES, "", "Commands (* local data folder only):", *lines ].join("\n")
    end

    def boot_rails(require_database: true)
      require File.expand_path("../../config/environment", __dir__)
      return unless require_database

      primary = ActiveRecord::Base.configurations.configs_for(env_name: Rails.env, name: "primary") ||
                ActiveRecord::Base.configurations.configs_for(env_name: Rails.env).first
      db_path = primary && File.expand_path(primary.database)
      return unless db_path

      case database_state(db_path)
      when :missing
        raise MissingDatabase, "no database at #{db_path}; run bin/setup, bin/rails db:prepare or bin/rapport restore <file>"
      when String
        raise MissingDatabase, "the database at #{db_path} cannot be opened (#{database_state(db_path)}); " \
          "check the folder's permissions, or restore a backup with bin/rapport restore <file> --force"
      end
    end

    def show_help(text)
      out.puts text
      OK
    end

    def read_password(prompt = "Password: ")
      if input.respond_to?(:tty?) && input.tty? && input.respond_to?(:noecho)
        err.print(prompt)
        password = input.noecho(&:gets)
        err.puts
      else
        password = input.gets
      end
      password&.chomp.to_s
    end

    def usage_error(message = nil, text: usage)
      err.puts "rapport: #{message}" if message
      err.puts text if text
      USAGE
    end

    private
      # :ready, :missing (no file, or a file with no schema), or the reason
      # a file that is there could not be opened.
      def database_state(path)
        return :missing unless File.file?(path) && File.size(path).positive?

        require "sqlite3"
        db =
          if File.file?("#{path}-wal") && File.size("#{path}-wal").positive?
            SQLite3::Database.new(path, readonly: true)
          else
            uri = "file:#{path.gsub('%', '%25').gsub('?', '%3F').gsub('#', '%23')}?immutable=1"
            SQLite3::Database.new(uri, readonly: true)
          end
        found = db.get_first_value("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'schema_migrations' LIMIT 1")
        found.nil? ? :missing : :ready
      rescue SQLite3::Exception => e
        e.message.lines.first.to_s.strip.delete_suffix(":")
      ensure
        db&.close
      end
  end
end

require_relative "data_dir"
require_relative "cli/config"
require_relative "cli/remote_client"
require_relative "cli/record_helpers"
Dir[File.expand_path("cli/*.rb", __dir__)].sort.each { |file| require file }
