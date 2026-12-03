Rapport::CLI.command "help", "Show this help" do |_args, cli|
  cli.out.puts cli.usage
  Rapport::CLI::OK
end
