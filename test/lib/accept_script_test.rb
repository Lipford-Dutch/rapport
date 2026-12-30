require "test_helper"
require "open3"

# scripts/accept.sh waits for two servers and gives each its own number of attempts.
class AcceptScriptTest < ActiveSupport::TestCase
  SCRIPT = Rails.root.join("scripts/accept.sh").read

  test "the test server gets 60 attempts to answer" do
    assert_attempts 60, "$port"
  end

  test "the production server gets 120 attempts to answer" do
    assert_attempts 120, "$prod_port"
  end

  # The bash of macOS (3.2) ends with 0 when a script stops on a variable that
  # is not set and has a trap on EXIT, so the acceptance could stop part way
  # and pass.
  test "only a run that gets to the last line passes" do
    assert_equal "finished=yes\n", SCRIPT.lines.last

    output, status = run_up_to_trap_then(': "$never_set"')
    assert_match(/never_set: unbound variable/, output)
    assert_not status.success?, "stopped on a variable that is not set, and passed"

    output, status = run_up_to_trap_then("exit 3")
    assert_equal 3, status.exitstatus, output

    output, status = run_up_to_trap_then("finished=yes")
    assert status.success?, output
  end

  private
    # Runs a copy of the script as it stands up to its trap, and then the line.
    def run_up_to_trap_then(line)
      Dir.mktmpdir do |dir|
        copy = Pathname(dir).join("scripts/accept.sh")
        copy.dirname.mkpath
        copy.write("#{SCRIPT[/\A.*?^trap [^\n]*EXIT\n/m]}#{line}\n")
        Open3.capture2e({ "TMPDIR" => dir }, "/bin/bash", copy.to_s)
      end
    end

    def assert_attempts(limit, port)
      assert wait_for(port, answers_at: limit).success?, "gave up before attempt #{limit}"
      assert_not wait_for(port, answers_at: limit + 1).success?, "still waiting after attempt #{limit}"
    end

    # Runs the script's own function and call, with a server that answers at the given attempt.
    def wait_for(port, answers_at:)
      function = SCRIPT[/^wait_for_up\(\) \{\n.*?^\}\n/m]
      call = SCRIPT[/^wait_for_up "#{Regexp.escape(port)}" .*$/]
      _output, status = Open3.capture2e("bash", "-euc", <<~BASH)
        port=1 prod_port=2 scratch=/nonexistent tries=0
        curl() { tries=$((tries + 1)); [ "$tries" -ge #{answers_at} ]; }
        sleep() { :; }
        #{function}
        #{call}
      BASH
      status
    end
end
