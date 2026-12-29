"""Start the bundled Local Workspace as desktop/src-tauri/src/main.rs does."""

import os
import secrets
import shutil
import signal
import socket
import subprocess
import sys
import tempfile
import time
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


def smoke(resources, tmp):
    # Puma creates tmp/restart.txt. Keep all test writes out of the installer.
    app = shutil.copytree(resources / "app", tmp / "app")
    windows = os.name == "nt"
    ruby = resources / "ruby/bin" / ("ruby.exe" if windows else "ruby")
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        port = str(sock.getsockname()[1])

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
        env.update(SYSTEMROOT=root, USERPROFILE=str(tmp), PATH=f"{ruby.parent};{root}/System32;{root}")

    subprocess.run([ruby, "bin/rails", "db:prepare"], env=env, cwd=app, check=True, timeout=180)
    command = [
        ruby, "-rbundler/setup", "-e", "load Gem.bin_path('puma', 'puma')", "--",
        "-C", "config/puma.rb", "-b", f"tcp://127.0.0.1:{port}", "-e", "production",
        "--pidfile", env["PIDFILE"],
    ]
    server = subprocess.Popen(command, cwd=app, env=dict(env, SOLID_QUEUE_IN_PUMA="1"),
                              start_new_session=not windows)
    try:
        wait_for_health(server, port)
        subprocess.run([ruby, "bin/rails", "runner", "-"], input=JOB, text=True,
                       cwd=app, env=env, check=True, timeout=90)
        if server.poll() is not None:
            raise SystemExit("Server stopped while processing the job")
    finally:
        if server.poll() is None:
            server.terminate()
        try:
            server.wait(timeout=10)
        finally:
            # On Unix the server may have forked children. On Windows all
            # workers are threads in the server itself.
            if not windows:
                try:
                    os.killpg(server.pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass


if __name__ == "__main__":
    resources = Path(sys.argv[1] if len(sys.argv) > 1 else "desktop/src-tauri/resources")
    with tempfile.TemporaryDirectory() as tmp:
        smoke(resources.resolve(), Path(tmp))
