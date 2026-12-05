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

    Command = Struct.new(:name, :summary, :usage, :action)
    HELP_FLAGS = %w[-h --help].freeze

    COMMANDS = {}

    # usage: the command's own help, printed for -h or --help anywhere on its line.
    def self.command(name, summary, usage: nil, &action)
      COMMANDS[name] = Command.new(name, summary, usage, action)
    end

    attr_reader :out, :err, :input

    def initialize(out: $stdout, err: $stderr, input: $stdin)
      @out = out
      @err = err
      @input = input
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

      command.action.call(args, self)
    end

    def usage
      width = COMMANDS.keys.map(&:length).max || 0
      lines = COMMANDS.values.sort_by(&:name).map { |c| "  #{c.name.ljust(width)}  #{c.summary}" }
      [ "Usage: bin/rapport <command> [options]", "", "Commands:", *lines ].join("\n")
    end

    def boot_rails
      require File.expand_path("../../config/environment", __dir__)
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
  end
end

require_relative "cli/record_helpers"
Dir[File.expand_path("cli/*.rb", __dir__)].sort.each { |file| require file }
