# Optional review aid (gem install debride). Rails and ERB can call methods
# indirectly, so inspect each new candidate before removing anything.
desc "Compare unused Ruby methods with BASE (default origin/main), excluding tests"
task :dead_code do
  require "open3"
  require "tmpdir"

  paths = %w[app lib config]
  scan = lambda do |dir|
    output, status = Bundler.with_unbundled_env do
      Open3.capture2("debride", "--rails", "--json", *paths, chdir: dir)
    end
    abort "Debride failed" unless status.success?
    JSON.parse(output).fetch("missing").flat_map do |owner, entries|
      entries.map { |name, location| [ "#{owner}##{name}", location ] }
    end.to_h
  end

  base = ENV.fetch("BASE", "origin/main")
  previous = Dir.mktmpdir do |dir|
    statuses = Open3.pipeline([ "git", "archive", base, *paths ], [ "tar", "-x", "-C", dir ])
    abort "Could not extract #{base}" unless statuses.all?(&:success?)
    scan.call(dir)
  end
  added = scan.call(".").except(*previous.keys)
  added.each { |name, location| warn "#{location}  #{name}" }
  abort "Review #{added.size} new unused Ruby candidates" if added.any?
end
