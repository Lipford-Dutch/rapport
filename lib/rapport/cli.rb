require_relative "version"

module Rapport
  # The bin/rapport dispatcher. Each command is a name, a one-line summary and
  # a callable taking (args, cli) and returning an exit code. Commands that need
  # the database boot Rails themselves with CLI#boot_rails; `version` does not.
  class CLI
    OK = 0
    ERROR = 1
    USAGE = 2
    NOT_FOUND = 3
    INVALID = 4

    Command = Struct.new(:name, :summary, :action)

    COMMANDS = {}

    def self.command(name, summary, &action)
      COMMANDS[name] = Command.new(name, summary, action)
    end

    command "version", "Print the version" do |_args, cli|
      cli.out.puts "rapport #{Rapport::VERSION}"
      OK
    end

    command "help", "Show this help" do |_args, cli|
      cli.out.puts cli.usage
      OK
    end

    attr_reader :out, :err

    def initialize(out: $stdout, err: $stderr)
      @out = out
      @err = err
    end

    def run(argv)
      name, *args = argv
      name = "help" if %w[-h --help].include?(name)
      name = "version" if %w[-v --version].include?(name)

      command = COMMANDS[name]
      return usage_error(name ? "unknown command: #{name}" : nil) unless command

      command.action.call(args, self)
    end

    def usage
      width = COMMANDS.keys.map(&:length).max
      lines = COMMANDS.values.map { |c| "  #{c.name.ljust(width)}  #{c.summary}" }
      [ "Usage: bin/rapport <command> [options]", "", "Commands:", *lines ].join("\n")
    end

    def boot_rails
      require File.expand_path("../../config/environment", __dir__)
    end

    private
      def usage_error(message)
        err.puts "rapport: #{message}" if message
        err.puts usage
        USAGE
      end
  end
end
