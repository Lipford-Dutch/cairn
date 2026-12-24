# The HTTP API (docs/AGENTS-API.md). Every action calls Cairn::AgentApi, which
# checks the shape of what is sent, finds records through the member's Access
# and calls the same model methods as the web UI. JSON in, JSON out. An error
# is { "error": why }, or an RFC 9457 problem document, with error in it too,
# for a request that accepts application/problem+json.
class Api::BaseController < ActionController::API
  include AgentAuthentication

  PROBLEM_JSON = "application/problem+json".freeze

  wrap_parameters false

  rescue_from NotAllowed, with: ->(error) { render_error error.message.upcase_first, :forbidden }
  rescue_from ActiveRecord::RecordNotFound, with: ->(_error) { render_error "Not found.", :not_found }
  rescue_from Cairn::AgentApi::Invalid, with: ->(error) { render_error error.message.upcase_first, :unprocessable_entity }
  rescue_from ActiveRecord::RecordInvalid, with: ->(error) { render_error error.record.errors.full_messages.to_sentence, :unprocessable_entity }
  rescue_from WorkRequest::Conflict, with: ->(error) { render_error "Refused: #{error.message}.", :conflict }
  rescue_from ActionController::ParameterMissing, with: ->(error) { render_error error.message.upcase_first, :bad_request }
  rescue_from ActionDispatch::Http::Parameters::ParseError,
    with: ->(_error) { render_error "The request body is not valid JSON.", :bad_request }

  private
    # Rails takes the nulls out of the lists in a JSON body, so [null] would
    # read as [], which clears. A list is read from the body as it was sent,
    # and the null is refused with everything else that is not an id.
    def raw(name)
      value = params[name]
      value = json_body.fetch(name.to_s, value) if value.is_a?(Array) && !in_address?(name)
      value.is_a?(Array) ? value.map { |item| item.is_a?(ActionController::Parameters) ? item.to_unsafe_h : item } : value
    end

    # The JSON body before Rails changes it; empty for any other body. A list
    # at the top is no parameters of ours.
    def json_body
      @json_body ||= begin
        body = ActiveSupport::JSON.decode(request.raw_post) if request.content_mime_type&.symbol == :json && request.raw_post.present?
        body.is_a?(Hash) ? body : {}
      end
    end

    # Rails lets the path and the query win over the body.
    def in_address?(name)
      request.path_parameters.key?(name.to_sym) || request.query_parameters.key?(name)
    end

    def render_error(message, status, **more)
      return render(json: { error: message, **more }, status: status) unless request.accept.to_s.include?(PROBLEM_JSON)

      code = Rack::Utils.status_code(status)
      problem = { type: "about:blank", title: Rack::Utils::HTTP_STATUS_CODES[code], status: code, detail: message, error: message, **more }
      render json: problem, status: status, content_type: PROBLEM_JSON
    end
end
