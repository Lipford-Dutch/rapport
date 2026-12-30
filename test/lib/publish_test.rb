require "test_helper"
require "open3"

# scripts/publish.py against a stand-in for gh that keeps one repository in a file.
class PublishTest < ActiveSupport::TestCase
  GH = <<~'RUBY'
    #!/usr/bin/env ruby
    require "json"
    require "digest"
    file = ENV.fetch("STATE")
    state = JSON.parse(File.read(file))
    args = ARGV.join(" ")
    release = state["releases"].first
    writes = true
    case args
    when %r{\Aapi --paginate --slurp repos/o/r/releases\?} then puts [ state["releases"] ].to_json; writes = false
    when %r{\Aapi repos/o/r/commits/refs/tags/v} then puts({ sha: state["tag"] }.to_json); writes = false
    when %r{\Aapi repos/o/r/git/ref/tags/v} then puts({ object: { type: "tag", sha: "note" } }.to_json); writes = false
    when "api repos/o/r/git/tags/note" then puts({ object: { type: "commit", sha: state["tag"] } }.to_json); writes = false
    when %r{\Aapi --method DELETE repos/o/r/releases/assets/(\d+)} then release["assets"].reject! { |a| a["id"] == $1.to_i }
    when /\Arelease create (\S+) .*--draft --verify-tag/
      state["releases"].unshift({ tag_name: $1, draft: true, prerelease: false, author: { login: "github-actions[bot]" }, assets: [] })
    when /\Arelease upload/
      ARGV.grep(%r{\A/}).each_with_index do |path, index|
        abort "stopped halfway" if ENV["BREAK_AFTER"] == index.to_s && File.write(file, state.to_json)
        abort "taken" if release["assets"].any? { |a| a["name"] == File.basename(path) }
        release["assets"] << { id: 100 + index, name: File.basename(path), state: "uploaded", digest: "sha256:#{Digest::SHA256.file(path).hexdigest}" }
      end
    when /\Arelease edit (\S+) .*--draft=false --latest=(true|false)\z/
      release["draft"] = false
      state["latest"] = $1 if $2 == "true"
    else abort "unexpected: #{args}"
    end
    state["writes"] += 1 if writes
    File.write(file, state.to_json)
  RUBY
  KINDS = %w[Linux-amd64.deb Linux-x86_64.AppImage Windows-x64-setup.exe macOS-arm64-signed.dmg].freeze

  setup do
    @dir = File.realpath(Dir.mktmpdir)
    Dir.mkdir(File.join(@dir, "bin"))
    File.write(File.join(@dir, "bin/gh"), GH, perm: 0o755)
    repository
  end

  teardown { FileUtils.remove_entry(@dir) }

  test "all four files are attached to a new release, which is then published" do
    assert_published "attached 4 files"
  end

  test "a run that broke off is finished by running it again" do
    assert_match "stopped halfway", publish(env: { "BREAK_AFTER" => "2" }).first
    assert state["releases"].first["draft"]
    assert_published "attached 2 files to v1.2.3; 2 were already there"
    assert_published "attached 0 files to v1.2.3; 4 were already there"
  end

  test "an upload that broke off is made again" do
    repository assets: [ { id: 7, name: "Rapport-v1.2.3-Linux-amd64.deb", state: "starter", digest: nil } ]
    assert_published "attached 4 files"
  end

  test "another build never joins files that are already published" do
    repository assets: [ asset("Linux-amd64.deb", "an earlier build") ]
    before = state
    output, status = publish
    assert_not status.success?
    assert_match "already has other files named Rapport-v1.2.3-Linux-amd64.deb. Nothing was attached", output
    assert_equal before, state
  end

  test "another build replaces all of a draft that was never published" do
    repository draft: true, assets: KINDS.first(2).map.with_index { |kind, id| asset(kind, "an earlier build", id) }
    assert_published "attached 4 files"
  end

  test "a draft that a person made gets the files and stays a draft" do
    repository draft: true, author: "someone", assets: []
    output, status = publish
    assert status.success?, output
    assert_match "draft that a person made", output
    assert state["releases"].first["draft"]
    assert_equal 4, state["releases"].first["assets"].size
  end

  test "a release is the latest unless a newer version is out" do
    repository draft: true, assets: []
    assert_published "attached 4 files"
    assert_equal "v1.2.3", state["latest"]

    { "v1.10.0" => nil, "v1.2.2" => "v1.2.3" }.each do |other, latest|
      repository draft: true, assets: [], others: [ other ]
      assert_published "attached 4 files"
      latest ? assert_equal(latest, state["latest"]) : assert_nil(state["latest"])
    end
  end

  test "nothing is attached for a tag that names another commit, or without every file" do
    before = state
    assert_match "does not name the commit that was built", publish(env: { "GITHUB_SHA" => "other" }).first
    File.delete(File.join(files("v1.2.3"), "Rapport-v1.2.3-Linux-amd64.deb"))
    assert_match "Expected", publish(folder: File.join(@dir, "v1.2.3")).first
    assert_equal before, state
  end

  test "the rehearsal goes to the end and changes nothing" do
    repository assets: KINDS.map { |kind| asset(kind, "published") }
    before = state
    output, status = publish("--rehearse", folder: files("dryrun"))
    assert status.success?, output
    assert_match(/Would run: gh release upload v1\.2\.3 .*Rapport-dryrun-macOS-arm64-signed\.dmg$/, output)
    assert_match "PASS rehearsed with v1.2.3 at built, and changed nothing", output
    assert_equal before, state
  end

  private
    def repository(assets: nil, draft: false, author: "github-actions[bot]", others: [])
      release = { tag_name: "v1.2.3", draft: draft, prerelease: false, author: { login: author }, assets: assets }
      others = others.map { |tag| { tag_name: tag, draft: false, prerelease: false, author: { login: author }, assets: [] } }
      File.write(File.join(@dir, "state"), { tag: "built", writes: 0, releases: (assets ? [ release ] : []) + others }.to_json)
    end

    def asset(kind, content, id = 1)
      { id: id, name: "Rapport-v1.2.3-#{kind}", state: "uploaded", digest: "sha256:#{Digest::SHA256.hexdigest(content)}" }
    end

    def state = JSON.parse(File.read(File.join(@dir, "state")))

    def files(label)
      File.join(@dir, label).tap do |folder|
        FileUtils.mkdir_p(folder)
        KINDS.each { |kind| File.write(File.join(folder, "Rapport-#{label}-#{kind}"), "this build's #{kind}") }
      end
    end

    def publish(*options, folder: files("v1.2.3"), env: {})
      env = { "PATH" => "#{@dir}/bin:#{ENV["PATH"]}", "STATE" => File.join(@dir, "state"), "GITHUB_REPOSITORY" => "o/r",
              "RELEASE_TAG" => "v1.2.3", "GITHUB_SHA" => "built" }.merge(env)
      Open3.capture2e(env, "python3", "scripts/publish.py", *options, folder)
    end

    def assert_published(says)
      output, status = publish
      assert status.success?, output
      assert_match says, output
      release = state["releases"].first
      assert_not release["draft"]
      built = KINDS.map { |kind| "sha256:#{Digest::SHA256.hexdigest("this build's #{kind}")}" }
      assert_equal built.sort, release["assets"].map { |a| a["digest"] }.sort
    end
end
