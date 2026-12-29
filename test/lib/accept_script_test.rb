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

  private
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
