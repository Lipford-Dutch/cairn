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
# The default is 5 threads: up to 2 may be held by connectors waiting for work
# (CAIRN_CONNECTOR_WAITS, lib/cairn/work/waiting.rb), leaving 3 for people.
#
# Any libraries that use a connection pool or another resource pool should
# be configured to provide at least as many connections as the number of
# threads. This includes Active Record's `pool` parameter in `database.yml`.
threads_count = ENV.fetch("RAILS_MAX_THREADS", 5)
threads threads_count, threads_count

# Specifies the `port` that Puma will listen on to receive requests; default is 3000.
port ENV.fetch("PORT", 3000)

# Allow puma to be restarted by `bin/rails restart` command. It writes
# tmp/restart.txt in the app's folder as it starts, which in the desktop app is
# inside the signed Cairn.app: macOS then finds the app changed.
plugin :tmp_restart unless ENV["CAIRN_DESKTOP"]

# The desktop app's server ends with the app, also after a force quit. Before
# Solid Queue's plugin, whose wait for its process this one limits.
if ENV["CAIRN_STOP_WITH_APP"]
  $LOAD_PATH.unshift File.expand_path("../lib", __dir__)
  plugin :stop_with_app
end

# Run the Solid Queue supervisor inside of Puma for single-server deployments:
# a forked process, or threads in the server where Ruby cannot fork (Windows).
if ENV["SOLID_QUEUE_IN_PUMA"]
  require_relative "../lib/cairn/queue_mode"
  plugin :solid_queue
  solid_queue_mode Cairn.solid_queue_mode
end

# Specify the PID file. Defaults to tmp/pids/server.pid in development.
# In other environments, only set the PID file if requested.
pidfile ENV["PIDFILE"] if ENV["PIDFILE"]

# A stop ends connectors' long waits within a second, instead of after up to
# 25 seconds (Cairn::Work::Waiting). Set after Puma has set its own handler.
after_booted { Cairn::Work::Waiting.end_waits_on_term }
