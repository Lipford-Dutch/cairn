# The HTTP API for agents (docs/AGENTS-API.md). Every action calls
# Pmb::AgentApi, which finds records through the agent's Access and calls the
# same model methods as the web UI. JSON in, JSON out.
class Api::BaseController < ActionController::API
  include AgentAuthentication

  rescue_from NotAllowed, with: ->(error) { render_error error.message.upcase_first, :forbidden }
  rescue_from ActiveRecord::RecordNotFound, with: ->(_error) { render_error "Not found.", :not_found }
  rescue_from Pmb::AgentApi::Invalid, with: ->(error) { render_error error.message.upcase_first, :unprocessable_entity }
  rescue_from ActionController::ParameterMissing, with: ->(error) { render_error error.message.upcase_first, :bad_request }

  private
    # A true or false sent as JSON, or as "true"/"false" in a form; nil when absent.
    def boolean_param(name)
      return unless params.key?(name)

      ActiveModel::Type::Boolean.new.cast(params[name])
    end

    def optional(*names)
      names.index_with { |name| params[name] }.compact.symbolize_keys
    end
end
