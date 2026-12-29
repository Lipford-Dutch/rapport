require "stringio"
require_relative "../../lib/rapport/cli"

module CliTestHelper
  def run_cli(*argv, input: "", env: ENV)
    out = StringIO.new
    err = StringIO.new
    cli = Rapport::CLI.new(out: out, err: err, input: StringIO.new(input), env: env)
    code = cli.run(argv.flatten(1))
    [ out.string, err.string, code ]
  end
end
