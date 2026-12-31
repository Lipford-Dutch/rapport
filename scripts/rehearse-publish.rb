#!/usr/bin/env ruby
# Asks GitHub what publishing asks, before there is a tag to publish. A dry run
# of release-desktop.yml runs it with the files it built:
#
#   ruby scripts/rehearse-publish.rb <folder>
#
# with GITHUB_REPOSITORY and GH_TOKEN (one that may only read) set. It plays two
# cases against the newest public release and changes nothing: its own files
# again, which must all be skipped, and this build's files under its names, which
# must be refused.
require "fileutils"
require "tmpdir"
require_relative "publish-release"

folder = ARGV.fetch(0)
repo = ENV.fetch("GITHUB_REPOSITORY")
tag = JSON.parse(PublishRelease::GH.call("api", "repos/#{repo}/releases?per_page=100")).find { |release| !release["draft"] }["tag_name"]
# The commit of the tag, found another way than publish-release.rb does. An
# annotated tag has a second line, which names the commit.
refs, status = Open3.capture2("git", "ls-remote", "https://github.com/#{repo}", "refs/tags/#{tag}", "refs/tags/#{tag}^{}")
abort "::error::git does not name the commit of #{tag}" unless status.success? && !refs.empty?
sha = refs.lines.last.split.first
$stdout.sync = true
puts "Rehearsing with #{tag} at #{sha}"

Dir.mktmpdir do |work|
  play = lambda do |files|
    # This tree may have a newer version than that release.
    PublishRelease.new(folder: files, tag: tag, sha: sha, repo: repo, dry_run: true, versions: {}).run
  end

  puts "== Its own files again: all are skipped"
  same = File.join(work, "same")
  PublishRelease::GH.call("release", "download", tag, "--repo", repo, "--dir", same,
    *PublishRelease.names(tag).flat_map { |name| [ "--pattern", name ] })
  said = play.(same)
  puts said
  abort "::error::its own files were not all skipped" unless said == "Would upload 0 of 4 files to #{tag}. Nothing was changed."

  puts "== This build under its names: refused"
  other = File.join(work, "other")
  FileUtils.mkdir other
  PublishRelease.names(tag).each do |name|
    built = Dir[File.join(folder, "*#{File.extname(name)}")]
    abort "::error::this build has #{built.size} #{File.extname(name)} files, not one" unless built.one?
    FileUtils.cp built.first, File.join(other, name)
  end
  begin
    play.(other)
    abort "::error::other files under the names of #{tag} were not refused"
  rescue PublishRelease::Refused => error
    puts "Refused: #{error.message}"
    left_out = PublishRelease.names(tag).reject { |name| error.message.include?(name) }
    abort "::error::not refused for #{left_out.join(", ")}" if left_out.any?
  end
end
puts "Rehearsed with #{tag}. Nothing was uploaded or changed."
