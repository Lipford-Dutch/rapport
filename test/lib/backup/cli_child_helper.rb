# Runs bin/rapport and bin/rails in child processes against a scratch data
# folder (@dir, @env), each with a deadline; a child is always reaped.
module CliChildHelper
  DEADLINE = 120

  def run_child(*command, stdin: File::NULL, env: {})
    out_path = File.join(@dir, "out")
    err_path = File.join(@dir, "err")
    pid = Process.spawn(@env.merge(env), *command, chdir: Rails.root.to_s, out: out_path, err: err_path, in: stdin, pgroup: true)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + DEADLINE
    status = nil
    until (status = Process.wait2(pid, Process::WNOHANG)&.last)
      flunk "#{command.join(' ')} ran past #{DEADLINE}s" if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
      sleep 0.05
    end
    [ File.read(out_path), File.read(err_path), status.exitstatus ]
  ensure
    if pid && status.nil?
      Process.kill("KILL", -pid) rescue nil
      Process.wait(pid) rescue nil
    end
  end

  def rails_runner(code)
    out, err, code_ = run_child("bin/rails", "runner", code)
    assert_equal 0, code_, err
    out
  end
end
