# This configuration file will be evaluated by Puma. The top-level methods that
# are invoked here are part of Puma's configuration DSL. For more information
# about methods provided by the DSL, see https://puma.io/puma/Puma/DSL.html.
#
# Puma starts a configurable number of processes (workers) and each process
# serves each request in a thread from an internal thread pool.
#
# You can control the number of workers using ENV["WEB_CONCURRENCY"]. You
# should only set this value when you want to run 2 or more workers. The
# default is already 1. You can set it to `auto` to automatically start a worker
# for each available processor.
#
# The ideal number of threads per worker depends both on how much time the
# application spends waiting for IO operations and on how much you wish to
# prioritize throughput over latency.
#
# As a rule of thumb, increasing the number of threads will increase how much
# traffic a given process can handle (throughput), but due to CRuby's
# Global VM Lock (GVL) it has diminishing returns and will degrade the
# response time (latency) of the application.
#
# The default is set to 3 threads as it's deemed a decent compromise between
# throughput and latency for the average Rails application.
#
# Any libraries that use a connection pool or another resource pool should
# be configured to provide at least as many connections as the number of
# threads. This includes Active Record's `pool` parameter in `database.yml`.
threads_count = ENV.fetch("RAILS_MAX_THREADS", 3)
threads threads_count, threads_count

# Specifies the `port` that Puma will listen on to receive requests; default is 3000.
port ENV.fetch("PORT", 3000)

# Allow puma to be restarted by `bin/rails restart` command. Not in the desktop
# app: the plugin writes tmp/restart.txt, and a signed app must not change.
plugin :tmp_restart unless ENV["RAPPORT_STOP_WITH_APP"]

# The desktop app's server ends with the app (lib/puma/plugin/stop_with_app.rb).
# Before the queue, which it gives a time to stop.
if ENV["RAPPORT_STOP_WITH_APP"]
  $LOAD_PATH.unshift File.expand_path("../lib", __dir__)
  plugin :stop_with_app
end

# Windows Ruby cannot fork a supervisor. Run the queue in threads there.
if ENV["SOLID_QUEUE_IN_PUMA"]
  plugin :solid_queue
  solid_queue_mode Process.respond_to?(:fork) ? :fork : :async
end

# Open SQLite after Solid Queue forks so the child never inherits the connection.
plugin :live_update_database if ENV["RAPPORT_STOP_WITH_APP"] && ENV["RAILS_ENV"] == "production"

# Specify the PID file. Defaults to tmp/pids/server.pid in development.
# In other environments, only set the PID file if requested.
pidfile ENV["PIDFILE"] if ENV["PIDFILE"]

# Hold the data-folder lock in the Puma process (inherited by any workers) so
# bin/rapport restore refuses while this server runs against the same data.
require_relative "../lib/rapport/data_dir"
require_relative "../lib/rapport/server_lock"
Rapport::ServerLock.only_app_server! if ENV["RAPPORT_STOP_WITH_APP"]
Rapport::ServerLock.acquire!
