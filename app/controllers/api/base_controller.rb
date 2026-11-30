# The HTTP API for agents (docs/AGENTS-API.md). Every action calls
# Cairn::AgentApi, which checks the shape of what is sent, finds records through
# the agent's Access and calls the same model methods as the web UI. JSON in,
# JSON out; fields the API does not know are ignored.
class Api::BaseController < ActionController::API
  include AgentAuthentication

  rescue_from NotAllowed, with: ->(error) { render_error error.message.upcase_first, :forbidden }
  rescue_from ActiveRecord::RecordNotFound, with: ->(_error) { render_error "Not found.", :not_found }
  rescue_from Cairn::AgentApi::Invalid, with: ->(error) { render_error error.message.upcase_first, :unprocessable_entity }
  rescue_from ActionController::ParameterMissing, with: ->(error) { render_error error.message.upcase_first, :bad_request }
  rescue_from ActionDispatch::Http::Parameters::ParseError,
    with: ->(_error) { render_error "The request body is not valid JSON.", :bad_request }

  private
    # The fields of these names that were sent, as sent (a missing one is
    # left out; a null one is kept, so it can clear a date).
    def given(*names)
      names.select { |name| params.key?(name) }.index_with { |name| raw(name) }
    end

    def raw(name)
      value = params[name]
      value.is_a?(Array) ? value.map { |item| item.is_a?(ActionController::Parameters) ? item.to_unsafe_h : item } : value
    end
end
