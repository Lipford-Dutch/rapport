Rapport::CLI.command "version", "Print the version" do |_args, cli|
  cli.out.puts "rapport #{Rapport::VERSION}"
  Rapport::CLI::OK
end
