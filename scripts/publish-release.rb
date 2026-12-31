#!/usr/bin/env ruby
# Puts the desktop files on the GitHub release of their tag, and makes the
# release public only when all four are there:
#
#   ruby scripts/publish-release.rb [--dry-run] <folder>
#
# with TAG, SHA (the commit that was built), GITHUB_REPOSITORY and GH_TOKEN set.
# The release's notes are the version's section in CHANGELOG.md, and under it what
# every release says, .github/release-notes.md.
#
# The release is a draft, which only people with write access see, until its
# files are read back. A file that is there already is never replaced: the same
# one is skipped, and if one differs nothing is changed. It never deletes, and it
# never marks a release Latest: a person does, after opening the files (AGENTS.md).
# With --dry-run it asks GitHub the same questions and changes nothing.
require "digest"
require "json"
require "open3"

class PublishRelease
  Refused = Class.new(StandardError)

  KINDS = %w[Linux-amd64.deb Linux-x86_64.AppImage macOS-arm64-signed.dmg Windows-x64-setup.exe].freeze
  GH = lambda do |*command|
    out, err, status = Open3.capture3("gh", *command)
    raise Refused, "gh #{command.first(2).join(" ")} failed: #{err.strip.tr("\n", " ")}" unless status.success?
    out.force_encoding(Encoding::UTF_8) # Whatever language the computer is set to.
  end

  CHANGELOG = File.expand_path("../CHANGELOG.md", __dir__)
  EVERY_RELEASE = File.expand_path("../.github/release-notes.md", __dir__)

  def self.names(tag) = KINDS.map { |kind| "Rapport-#{tag}-#{kind}" }

  def initialize(folder:, tag:, sha:, repo:, dry_run: false, gh: GH, out: $stdout, changelog: CHANGELOG)
    @folder, @tag, @sha, @repo, @dry_run, @gh, @out, @changelog = folder, tag, sha, repo, dry_run, gh, out, changelog
    @names = self.class.names(tag)
  end

  # What it left, in one sentence. Raises Refused if it stopped.
  def run
    check_folder
    notes = notes_from_changelog
    check_tag
    latest = latest_tag
    release = find_release
    missing = missing_from(release)
    if @dry_run
      return "Would upload #{missing.size} of #{@names.size} files to #{@tag}" \
        "#{" and publish it, not marked Latest" if release.nil? || release["draft"]}. Nothing was changed."
    end

    unless release
      gh "release", "create", @tag, "--draft", "--verify-tag", "--title", "Rapport #{@tag}", "--notes", notes
    end
    # Without --clobber: a name taken since the look above is an error.
    gh "release", "upload", @tag, *missing.map { |name| File.join(@folder, name) } if missing.any?
    release = read_back
    return already_public(missing, latest) unless release["draft"]

    others = release["assets"].map { |asset| asset["name"] } - @names
    raise Refused, "other files are on it: #{others.join(", ")}" if others.any?
    check_tag
    gh "release", "edit", @tag, "--draft=false", "--latest=false"
    raise Refused, "it is still a draft after publishing" if read_back["draft"]

    now = latest_tag
    if now != latest
      raise Refused, "Latest moved from #{latest} to #{now}. Put it back: gh release edit #{latest} --latest"
    end
    "#{@tag} is public with its four files, and NOT marked Latest: that is still #{latest}. #{next_step(latest)}"
  rescue Refused => error
    raise Refused, "#{error.message}. #{state}"
  end

  private

  def gh(*command) = @gh.call(*command, "--repo", @repo)

  def ask(path, *flags) = JSON.parse(@gh.call("api", *flags, "repos/#{@repo}/#{path}"))

  def check_folder
    raise Refused, "#{@tag} is not a version" unless @tag.match?(/\Av\d+(\.\d+)+\z/)
    found = Dir.children(@folder).sort
    raise Refused, "#{@folder} does not hold the files of #{@tag}, but: #{found.join(", ")}" if found != @names.sort
    empty = @names.select { |name| File.zero?(File.join(@folder, name)) }
    raise Refused, "empty: #{empty.join(", ")}" if empty.any?
    @digests = @names.to_h { |name| [ name, "sha256:#{Digest::SHA256.file(File.join(@folder, name)).hexdigest}" ] }
  end

  # The section's text as it is, but each paragraph on one line: GitHub shows a
  # line break in a release's notes as a line break.
  def notes_from_changelog
    heading = /^## #{Regexp.escape(@tag.delete_prefix("v"))} .*\n/
    notes = File.read(@changelog, encoding: "UTF-8")[/#{heading}(.*?)(?=^## |\z)/m, 1].to_s.strip
    raise Refused, "CHANGELOG.md says nothing about #{@tag}" if notes.empty?
    every = File.read(EVERY_RELEASE, encoding: "UTF-8").gsub("THIS_TAG", @tag).strip
    notes = notes.gsub(/(?<=\S)\n(?! *(?:[-*+>|#]|\d+\. |```)|\n) */, " ")
    "#{notes}\n\n#{every}"
  end

  def check_tag
    named = ask("commits/refs/tags/#{@tag}")["sha"]
    raise Refused, "#{@tag} names #{named} now, but #{@sha} was built" if named != @sha
  end

  def latest_tag = ask("releases/latest")["tag_name"]

  # Asked as a list, drafts too, so that a failed question is an error and never
  # "there is no release".
  def find_release
    found = ask("releases?per_page=100", "--paginate", "--slurp").flatten(1).select { |release| release["tag_name"] == @tag }
    raise Refused, "there are #{found.size} releases for #{@tag}" if found.size > 1
    found.first
  end

  def missing_from(release)
    differ = []
    missing = @names.select do |name|
      there = release && release["assets"].find { |asset| asset["name"] == name }
      if there.nil?
        @out.puts "#{name}: not there yet"
        next true
      end
      if there["state"] == "uploaded" && there["digest"] == @digests[name]
        @out.puts "#{name}: already there, and the same"
      else
        differ << name
        explain name, there
      end
      false
    end
    return missing if differ.empty?

    raise Refused, "other files are there under these names: #{differ.join(", ")}. A file that is there is never replaced"
  end

  def explain(name, there)
    @out.puts "#{name}: already there, and NOT the same",
      "  there: #{there["state"]}, #{there["size"]} bytes, #{there["digest"]}",
      "  ours:  uploaded, #{File.size(File.join(@folder, name))} bytes, #{@digests[name]}"
    # Only for a file that GitHub says is not whole.
    return if there["state"] == "uploaded" || @dry_run

    @out.puts "  Its upload broke off. Delete this one file by hand, then re-run the failed jobs:",
      "    gh api --method DELETE repos/#{@repo}/releases/assets/#{there["id"]}"
  end

  def read_back
    release = find_release or raise Refused, "GitHub does not show the release"
    wrong = @names.reject do |name|
      release["assets"].any? { |asset| asset["name"] == name && asset["state"] == "uploaded" && asset["digest"] == @digests[name] }
    end
    raise Refused, "read back, these are missing or not the same: #{wrong.join(", ")}" if wrong.any?
    release
  end

  # A person published it early, or this is a run after the one that did.
  def already_public(missing, latest)
    done = missing.any? ? "It was public before all its files were there; #{missing.size} were added now." : "Nothing was changed."
    return "#{@tag} is public with its four files, and Latest. #{done}" if latest == @tag

    "#{@tag} is public with its four files, and NOT marked Latest: that is #{latest}. #{done} #{next_step(latest)}"
  end

  def next_step(latest)
    if version(latest) > version(@tag)
      return "#{latest} is newer, so leave it there."
    end
    "Next, a person downloads and opens the four files and reads the version inside; only then: " \
      "gh release edit #{@tag} --latest --repo #{@repo}. No other edit of the release before that."
  end

  def version(tag) = Gem::Version.new(tag.delete_prefix("v"))

  # After it stopped: what can people see?
  def state
    return "Nothing was changed." if @dry_run
    release = find_release
    return "There is no release #{@tag}." unless release
    release["draft"] ? "#{@tag} is a draft: only people with write access see it." : "#{@tag} is PUBLIC: look at it now."
  rescue Refused, JSON::ParserError
    "GitHub does not say what state #{@tag} is in: look at it now."
  end
end

if $PROGRAM_NAME == __FILE__
  dry_run = ARGV.delete("--dry-run")
  abort "usage: ruby scripts/publish-release.rb [--dry-run] <folder>" unless ARGV.size == 1
  begin
    $stdout.sync = true
    said = PublishRelease.new(folder: ARGV.first, tag: ENV.fetch("TAG"), sha: ENV.fetch("SHA"),
      repo: ENV.fetch("GITHUB_REPOSITORY"), dry_run: dry_run).run
    puts said
    File.write(ENV["GITHUB_STEP_SUMMARY"], "#{said}\n", mode: "a") if ENV["GITHUB_STEP_SUMMARY"]
  rescue PublishRelease::Refused => error
    abort "::error::#{error.message}"
  end
end
