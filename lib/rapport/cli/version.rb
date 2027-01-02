Rapport::CLI.command "version", "Print the version" do |_args, cli|
  cli.out.puts "rapport #{Rapport.version_with_commit}"
  Rapport::CLI::OK
end
