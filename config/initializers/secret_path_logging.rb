# Share links (/s/:token), calendar feeds (/calendar/feeds/:token.ics), invites
# (/join/:token) and password resets carry their secret in the path, and
# Rails writes the path in its "Started GET ..." line; filter_parameters hides
# only the parameter. This logs the path with the secret as [FILTERED].
class SecretPathLogger < Rails::Rack::Logger
  SECRET_PATHS = [
    %r{\A(/s/)[^/?.]+},
    %r{\A(/calendar/feeds/)[^/?.]+(?=\.ics)},
    %r{\A(/join/)[^/?.]+},
    %r{\A(/password_resets/)(?!new(?:[/?.]|\z))[^/?.]+}
  ].freeze

  def self.filter(path)
    SECRET_PATHS.reduce(path) { |filtered, pattern| filtered.sub(pattern) { "#{$1}[FILTERED]" } }
  end

  private
    def started_request_message(request)
      format('Started %s "%s" for %s at %s', request.raw_request_method, self.class.filter(request.filtered_path),
        request.remote_ip, Time.now)
    end
end

Rails.application.config.middleware.swap Rails::Rack::Logger, SecretPathLogger, Rails.application.config.log_tags
