"""Start the bundled Local Workspace as desktop/src-tauri/src/main.rs does."""

import json
import os
import re
import secrets
import shutil
import signal
import socket
import subprocess
import sys
import tempfile
import time
from contextlib import contextmanager
from http.client import HTTPConnection, HTTPException
from pathlib import Path

# Check work actually runs in Puma. A listening socket alone can outlive
# a failed Solid Queue startup briefly.
JOB = """
id = DailyDomainEventsJob.perform_later.provider_job_id or abort "Job was not queued"
loop do
  job = SolidQueue::Job.uncached { SolidQueue::Job.find(id) }
  abort "DailyDomainEventsJob failed" if job.failed?
  break if job.finished?
  sleep 0.25
end
puts "DailyDomainEventsJob finished"
"""

# Installed only in the temporary app. Block the first attempt until shutdown
# so the restart must pick up the same job, even on a fast runner.
INTERRUPTED_JOB = """
class DesktopSmokeJob < ApplicationJob
  def perform
    started = Rapport::DataDir.path("started")
    return if started.exist?
    started.write("running")
    Queue.new.pop
  end
end
"""


def free_port():
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        return sock.getsockname()[1]


def wait_for_health(server, port):
    deadline = time.monotonic() + 60
    while server.poll() is None and time.monotonic() < deadline:
        connection = HTTPConnection("127.0.0.1", port, timeout=2)
        try:
            connection.request("GET", "/up")
            if connection.getresponse().status == 200:
                print("GET /up returned 200", flush=True)
                return
        except (OSError, HTTPException):
            pass
        finally:
            connection.close()
        try:
            server.wait(timeout=0.25)
        except subprocess.TimeoutExpired:
            pass
    raise SystemExit(f"Local Workspace failed to start (exit code {server.poll()})")


@contextmanager
def running_server(command, app, env):
    windows = os.name == "nt"
    if windows:
        control = free_port()
        token = secrets.token_hex(24)
        command = command + ["--control-url", f"tcp://127.0.0.1:{control}", "--control-token", token]
    server = subprocess.Popen(command, cwd=app, env=dict(env, SOLID_QUEUE_IN_PUMA="1"),
                              start_new_session=not windows)
    try:
        wait_for_health(server, int(env["PORT"]))
        yield
        if server.poll() is not None:
            raise SystemExit("Server stopped while processing the job")
        if windows:
            connection = HTTPConnection("127.0.0.1", control, timeout=2)
            try:
                connection.request("GET", f"/stop?token={token}")
                if connection.getresponse().status != 200:
                    raise SystemExit("Puma refused to stop")
            finally:
                connection.close()
        else:
            server.terminate()
        server.wait(timeout=10)
    finally:
        if windows:
            if server.poll() is None:
                server.kill()
        else:
            try:
                os.killpg(server.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
        server.wait(timeout=10)


def smoke(resources, tmp):
    # Keep all test writes out of the installer.
    app = shutil.copytree(resources / "app", tmp / "app")
    windows = os.name == "nt"
    ruby = resources / "ruby/bin" / ("ruby.exe" if windows else "ruby")
    interpreter = [ruby]
    if sys.platform == "darwin":
        policy = '(version 1)(allow default)(deny file-read* (subpath "/opt/homebrew"))'
        interpreter = ["/usr/bin/sandbox-exec", "-p", policy, ruby]
    port = str(free_port())

    # Only the shipped Ruby and system programs should be on PATH.
    (tmp / "data").mkdir()
    (tmp / "bootsnap").mkdir()
    env = dict(
        HOME=str(tmp), TMPDIR=str(tmp), TEMP=str(tmp), TMP=str(tmp),
        PATH=f"{ruby.parent}:/usr/bin:/bin", LANG="en_US.UTF-8",
        PORT=port, PIDFILE=str(tmp / "server.pid"), BOOTSNAP_CACHE_DIR=str(tmp / "bootsnap"),
        RAILS_ENV="production", RACK_ENV="production", RAPPORT_DATA=str(tmp / "data"),
        SECRET_KEY_BASE=secrets.token_hex(64), RAPPORT_HOSTS="127.0.0.1,localhost",
        RAPPORT_ASSUME_SSL="false", RAILS_LOG_TO_STDOUT="true", RAILS_SERVE_STATIC_FILES="true",
        BUNDLE_GEMFILE=str(app / "Gemfile"), BUNDLE_PATH=str(app / "vendor/bundle"),
        BUNDLE_WITHOUT="development:test", BUNDLE_DEPLOYMENT="true",
    )
    if windows:
        root = os.environ["SYSTEMROOT"]
        env.update(USERPROFILE=str(tmp), PATH=f"{ruby.parent};{root}/System32;{root}")
        # With only these, PowerShell needs 20 s to list the processes, not 0.3 s.
        env = {name: value for name, value in os.environ.items() if not re.search("RUBY|GEM|BUNDLE", name)} | env

    def runner(code):
        subprocess.run([*interpreter, "bin/rails", "runner", "-"], input=code, text=True,
                       cwd=app, env=env, check=True, timeout=90)

    subprocess.run([*interpreter, "bin/rails", "db:prepare"], env=env, cwd=app, check=True, timeout=180)
    command = [
        *interpreter, "-rbundler/setup", "-e", "load Gem.bin_path('puma', 'puma')", "--",
        "-C", "config/puma.rb", "-b", f"tcp://127.0.0.1:{port}", "-e", "production",
        "--pidfile", env["PIDFILE"],
    ]
    # sandbox-exec becomes the server, so the shipped Ruby is what runs.
    server = [ruby, *command[len(interpreter):]]
    for pipe in (True, False):
        killed_app(server, app, env, pipe, unsure=pipe and sys.platform == "darwin")
        # With an assistant connected the outcome is the same, on Windows too:
        # a server left there is never taken for the assistant's.
        with mcp_server(ruby, app, env):
            killed_app(server, app, env, pipe)

    # On Windows the queue runs in server threads. This checks the server exit
    # there, but only a forked queue can show whether a separate worker outlives it.
    for _ in range(3):
        app_gone_while_opening(server, app, env)

    if windows:
        (app / "app/jobs/desktop_smoke_job.rb").write_text(INTERRUPTED_JOB)
        with running_server(command, app, env):
            runner("""
                DesktopSmokeJob.perform_later
                sleep 0.1 until Rapport::DataDir.path("started").exist?
                puts "Stopping Windows Local Workspace mid-job"
            """)

    with running_server(command, app, env):
        runner(JOB)
        if windows:
            runner("""
                loop do
                  job = SolidQueue::Job.uncached { SolidQueue::Job.find_by!(class_name: "DesktopSmokeJob") }
                  abort "Interrupted job failed" if job.failed?
                  break if job.finished?
                  sleep 0.25
                end
                puts "Interrupted job finished after restart"
            """)


# Stands in for the desktop app: starts the server, then waits to be killed.
APP = """
import subprocess, sys, time
pipe = subprocess.PIPE if sys.argv[1] == "pipe" else subprocess.DEVNULL
server = subprocess.Popen(sys.argv[2:], stdin=pipe)
time.sleep(600)
"""


def answers(port):
    try:
        socket.create_connection(("127.0.0.1", port), timeout=1).close()
        return True
    except OSError:
        return False


@contextmanager
def mcp_server(ruby, app, env):
    """A real assistant connection, which must go on answering."""
    env = dict(env, RAPPORT_LOCAL="1")
    del env["RAILS_LOG_TO_STDOUT"]  # Its standard output is the protocol.
    server = subprocess.Popen([ruby, "bin/rapport", "mcp"], cwd=app, env=env, text=True,
                              stdin=subprocess.PIPE, stdout=subprocess.PIPE)

    def ask(method, **params):
        server.stdin.write(json.dumps(dict(jsonrpc="2.0", id=1, method=method, params=params)) + "\n")
        server.stdin.flush()
        if "result" not in json.loads(server.stdout.readline()):
            raise SystemExit("The MCP server did not answer")

    try:
        ask("initialize", protocolVersion="2025-06-18", capabilities={}, clientInfo=dict(name="smoke", version="1"))
        yield
        ask("ping")
    finally:
        server.kill()
        server.wait(timeout=10)


def killed_app(command, app, env, pipe, unsure=False):
    """Kill the app the hard way, then check the workspace as a new start does."""
    port = int(env["PORT"])
    env = dict(env, SOLID_QUEUE_IN_PUMA="1", RAPPORT_CHECK_FULL="1")
    if pipe:
        env["RAPPORT_STOP_WITH_APP"] = "1"
    parent = subprocess.Popen([sys.executable, "-c", APP, "pipe" if pipe else "none", *map(str, command)],
                              cwd=app, env=env)
    try:
        wait_for_health(parent, port)
        check = [command[0], "lib/rapport/leftover_server.rb"]
        if os.name != "nt":
            code = subprocess.run(check, cwd=app, env=env, timeout=60).returncode
            if code != 76 or not answers(port):
                raise SystemExit(f"A server whose app is open was not left alone (exit {code})")
        if unsure:  # A Mac that does not say who uses the workspace.
            silent = "Rapport::LeftoverServer::LSOF.replace('/usr/bin/true'); Rapport::LeftoverServer.run!"
            code = subprocess.run([command[0], "-r./lib/rapport/leftover_server", "-e", silent],
                                  cwd=app, env=env, timeout=60).returncode
            if code != 77 or not answers(port):
                raise SystemExit(f"Without lsof the workspace check did not say it was unsure (exit {code})")
    finally:
        parent.kill()
        parent.wait(timeout=10)
    code = subprocess.run(check, cwd=app, env=env, timeout=60).returncode
    # Windows cannot show that a server without the pipe is safe to stop.
    held = os.name == "nt" and not pipe
    if (code, answers(port)) != ((75, True) if held else (0, False)):
        raise SystemExit(f"After a killed app (pipe={pipe}): exit {code}, server answers: {answers(port)}")
    print(f"App killed (pipe={pipe}): " + ("left alone, start refused" if held else "server gone"), flush=True)
    if held:
        os.kill(int(Path(env["PIDFILE"]).read_text()), signal.SIGTERM)


def app_gone_while_opening(command, app, env):
    """The app is gone before the server is up: it and its jobs process must end by themselves."""
    env = dict(env, SOLID_QUEUE_IN_PUMA="1", RAPPORT_STOP_WITH_APP="1")
    server = subprocess.Popen(command, cwd=app, env=env, stdin=subprocess.DEVNULL)
    try:
        server.wait(timeout=60)
    except subprocess.TimeoutExpired:
        raise SystemExit("The server of an app that went away while opening goes on running") from None
    finally:
        server.kill()
        server.wait(timeout=10)
    # The jobs process holds the workspace's lock too.
    held = "exit !Rapport::ServerLock.held?"
    check = [command[0], "-r./lib/rapport/data_dir", "-r./lib/rapport/server_lock", "-e", held]
    deadline = time.monotonic() + 15
    while subprocess.run(check, cwd=app, env=env, timeout=20).returncode:
        if time.monotonic() > deadline:
            raise SystemExit("The jobs process of an app that went away while opening goes on running")
        time.sleep(0.25)
    print("App gone while opening: server gone", flush=True)


if __name__ == "__main__":
    resources = Path(sys.argv[1] if len(sys.argv) > 1 else "desktop/src-tauri/resources")
    with tempfile.TemporaryDirectory() as tmp:
        smoke(resources.resolve(), Path(tmp))
