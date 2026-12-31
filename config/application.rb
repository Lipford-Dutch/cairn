require_relative "boot"

require "rails/all"

# Require the gems listed in Gemfile, including any gems
# you've limited to :test, :development, or :production.
Bundler.require(*Rails.groups)

require_relative "../lib/cairn/version"
require_relative "../lib/cairn/data"
require_relative "../lib/cairn/client_ip"
require_relative "../lib/cairn/deployment"
require_relative "../lib/cairn/restore_install"

# Before anything opens the database: wait for a restore that is running, finish
# one that was interrupted, or do not start. Only building the assets goes
# without: it reads no data, and in an image there is none to lock.
begin
  Cairn::RestoreInstall.enter unless defined?(Rake.application) && Rake.application.top_level_tasks == [ "assets:precompile" ]
rescue Cairn::RestoreInstall::Error => error
  abort "cairn: #{error.message}"
end

module Cairn
  class Application < Rails::Application
    # Initialize configuration defaults for originally generated Rails version.
    config.load_defaults 8.1

    # Please, add to the `ignore` list any other `lib` subdirectories that do
    # not contain `.rb` files, or that should not be reloaded or eager loaded.
    # Common ones are `templates`, `generators`, or `middleware`, for example.
    config.autoload_lib(ignore: %w[assets tasks puma cairn/version.rb cairn/data.rb cairn/client_ip.rb cairn/deployment.rb cairn/queue_mode.rb cairn/remote_cli.rb cairn/restore_install.rb cairn/disk.rb])

    # Configuration for the application, engines, and railties goes here.
    #
    # These settings can be overridden in specific environments using the files
    # in config/environments, which are processed later.
    #
    # config.eager_load_paths << Rails.root.join("extras")

    # The zone for "today", overdue and the calendar (CAIRN_TIME_ZONE).
    config.time_zone = Cairn::Deployment.time_zone

    # Attachments (M6). Cairn serves stored files itself, through FilesController,
    # after asking Access; Active Storage's own routes, which serve any signed
    # id to anyone, are not drawn (config/routes/files.rb draws the few that
    # uploads need). No previews or variants are made on the server.
    config.active_storage.draw_routes = false
    config.active_storage.previewers = []
    config.active_storage.variant_processor = :disabled

    # The largest file anyone may upload, in megabytes (CAIRN_MAX_FILE_MB).
    config.x.max_file_size = Cairn::Deployment.max_file_mb.megabytes
    # Push endpoints must be https; the test environment also takes http, for
    # the local fake push service the tests and scripts/accept.sh send to.
    config.x.push_insecure_endpoints = false

    # Behind a proxy or tunnel (M12): trust only this machine and
    # CAIRN_TRUSTED_PROXIES to say who the visitor is, and with
    # CAIRN_TUNNEL=cloudflare take Cloudflare's CF-Connecting-IP from a local
    # cloudflared. See lib/cairn/client_ip.rb.
    config.action_dispatch.trusted_proxies = Cairn::ClientIp.trusted_proxies
    config.middleware.insert_before ActionDispatch::RemoteIp, Cairn::ClientIp
  end
end
