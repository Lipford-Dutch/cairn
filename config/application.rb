require_relative "boot"

require "rails/all"

# Require the gems listed in Gemfile, including any gems
# you've limited to :test, :development, or :production.
Bundler.require(*Rails.groups)

require_relative "../lib/pmb/version"
require_relative "../lib/pmb/data"
require_relative "../lib/pmb/client_ip"
require_relative "../lib/pmb/deployment"

module Pmb
  class Application < Rails::Application
    # Initialize configuration defaults for originally generated Rails version.
    config.load_defaults 8.1

    # Please, add to the `ignore` list any other `lib` subdirectories that do
    # not contain `.rb` files, or that should not be reloaded or eager loaded.
    # Common ones are `templates`, `generators`, or `middleware`, for example.
    config.autoload_lib(ignore: %w[assets tasks pmb/version.rb pmb/data.rb pmb/client_ip.rb pmb/deployment.rb])

    # Configuration for the application, engines, and railties goes here.
    #
    # These settings can be overridden in specific environments using the files
    # in config/environments, which are processed later.
    #
    # config.time_zone = "Central Time (US & Canada)"
    # config.eager_load_paths << Rails.root.join("extras")

    # Attachments (M6). pmb serves stored files itself, through FilesController,
    # after asking Access; Active Storage's own routes, which serve any signed
    # id to anyone, are not drawn (config/routes/files.rb draws the few that
    # uploads need). No previews or variants are made on the server.
    config.active_storage.draw_routes = false
    config.active_storage.previewers = []

    # The largest file anyone may upload, in megabytes (PMB_MAX_FILE_MB).
    config.x.max_file_size = Integer(ENV.fetch("PMB_MAX_FILE_MB", "25")).megabytes
    # Push endpoints must be https; the test environment also takes http, for
    # the local fake push service the tests and scripts/accept.sh send to.
    config.x.push_insecure_endpoints = false

    # Behind a proxy or tunnel (M12): trust only this machine and
    # PMB_TRUSTED_PROXIES to say who the visitor is, and with
    # PMB_TUNNEL=cloudflare take Cloudflare's CF-Connecting-IP from a local
    # cloudflared. See lib/pmb/client_ip.rb.
    config.action_dispatch.trusted_proxies = Pmb::ClientIp.trusted_proxies
    config.middleware.insert_before ActionDispatch::RemoteIp, Pmb::ClientIp
  end
end
