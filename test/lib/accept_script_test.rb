require "test_helper"
require "open3"

# scripts/accept.sh waits for two servers and gives each its own number of attempts.
class AcceptScriptTest < ActiveSupport::TestCase
  SCRIPT = Rails.root.join("scripts/accept.sh").read

  test "the test server gets 60 attempts to answer" do
    assert_attempts 60, "server.log"
  end

  test "the production server gets 120 attempts to answer" do
    assert_attempts 120, "prod.log"
  end

  # In the bash that runs the script on a Mac. Its log may not be there yet.
  test "it asks the port that the server says it has, and no other" do
    Dir.mktmpdir do |dir|
      output, status = Open3.capture2e({ "scratch" => dir }, "/bin/bash", "-euo", "pipefail", "-c", <<~BASH)
        curl() { echo "asked $2"; }
        sleep() { echo "* Listening on http://127.0.0.1:4321" > "$scratch/server.log"; }
        #{SCRIPT[/^wait_for_up\(\) \{\n.*?^\}\n/m].sub("> /dev/null 2>&1", "")}
        wait_for_up "$scratch/server.log" 3
        echo "port $port"
      BASH
      assert status.success?, output
      assert_equal "asked http://127.0.0.1:4321/up\nport 4321\n", output
    end
  end

  # The bash of macOS (3.2) ends with 0 when a script stops on a variable that
  # is not set and has a trap on EXIT, so the acceptance could stop part way
  # and pass.
  %w[accept.sh docker-check.sh].each do |name|
    test "#{name} only passes when it gets to the last line" do
      script = Rails.root.join("scripts", name).read
      assert_equal "finished=yes\n", script.lines.last

      output, status = run_up_to_trap_then(script, ': "$never_set"')
      assert_match(/never_set: unbound variable/, output)
      assert_not status.success?, "stopped on a variable that is not set, and passed"

      output, status = run_up_to_trap_then(script, "exit 3")
      assert_equal 3, status.exitstatus, output

      output, status = run_up_to_trap_then(script, "finished=yes")
      assert status.success?, output
    end
  end

  test "CI requires every browser job before accepting Linux" do
    workflow = YAML.load_file(Rails.root.join(".github/workflows/ci.yml"))
    jobs = workflow.fetch("jobs")
    linux = jobs.fetch("linux")
    assert_equal "browser", linux.fetch("needs")
    assert_equal "always()", linux.fetch("if")
    assert_includes linux.fetch("steps").first.fetch("run"), 'test "${{ needs.browser.result }}" = success'
    assert_includes linux.fetch("steps").map { |step| step["run"] }, "bash scripts/accept.sh --browsers-passed"

    browser = jobs.fetch("browser")
    assert_equal false, browser.dig("strategy", "fail-fast")
    assert_operator browser.dig("strategy", "matrix", "part").length, :>, 1
    step = browser.fetch("steps").find { |item| item["run"] == "bin/rails test:system" }
    assert_equal "${{ strategy.job-index }}/${{ strategy.job-total }}", step.dig("env", "RAPPORT_SYSTEM_SHARD")
  end

  test "the browser jobs divide every class exactly once regardless of test order" do
    require_relative "../support/system_test_shard"
    methods = Array.new(125) { |i| "test_press_#{i}" }
    parts = 4.times.map { |i| SystemTestShard.select("DoublePressTest", methods.shuffle, "#{i}/4") }
    assert_equal methods.sort, parts.flatten.sort
    assert parts.all?(&:any?)
    assert_raises(ArgumentError) { SystemTestShard.select("DoublePressTest", methods, "4/4") }
    assert_raises(ArgumentError) { SystemTestShard.select("DoublePressTest", methods, "") }
  end

  private
    # Runs a copy of the script as it stands up to its trap, and then the line.
    def run_up_to_trap_then(script, line)
      Dir.mktmpdir do |dir|
        copy = Pathname(dir).join("scripts/accept.sh")
        copy.dirname.mkpath
        copy.write("#{script[/\A.*?^trap [^\n]*EXIT\n/m]}#{line}\n")
        Open3.capture2e({ "TMPDIR" => dir }, "/bin/bash", copy.to_s)
      end
    end

    def assert_attempts(limit, log)
      assert wait_for(log, answers_at: limit).success?, "gave up before attempt #{limit}"
      assert_not wait_for(log, answers_at: limit + 1).success?, "still waiting after attempt #{limit}"
    end

    # Runs the script's own function and call, with a server that answers at the given attempt.
    def wait_for(log, answers_at:)
      function = SCRIPT[/^wait_for_up\(\) \{\n.*?^\}\n/m]
      call = SCRIPT[%r{^wait_for_up "\$scratch/#{Regexp.escape(log)}" .*$}]
      _output, status = Open3.capture2e("bash", "-euc", <<~BASH)
        scratch=/nonexistent tries=0
        sed() { echo 1; }
        curl() { tries=$((tries + 1)); [ "$tries" -ge #{answers_at} ]; }
        sleep() { :; }
        #{function}
        #{call}
      BASH
      status
    end
end
