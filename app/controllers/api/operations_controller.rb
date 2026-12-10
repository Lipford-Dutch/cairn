# Every operation in the catalog (Cairn::Operations) that has a route. The
# route names the operation; its parameters are read from the request by name
# and the rest ignored, and what it returns is the JSON answer.
class Api::OperationsController < Api::BaseController
  RETRY_AFTER = 5 # seconds, when no waiting slot was free
  ETAG = /\A(?:W\/)?"(\d{1,19})(?:-\h+)?"\z/

  # Asked first, so a token that may not is refused whatever else it sent.
  before_action -> { agent_api.allow!(operation.scope) }
  # After that, so a refused request keeps no key.
  include Idempotent

  rescue_from Cairn::Operation::Changed,
    with: ->(error) { render_error "#{error.message.upcase_first}.", :precondition_failed, lock_version: error.lock_version }

  def run
    return if unmatched_etag?

    result = operation.call(agent_api, **arguments)
    response.headers["Retry-After"] = RETRY_AFTER.to_s if agent_api.cut_short?
    return render_markdown(result) if result.key?(:markdown)

    response.headers["ETag"] = etag(result) if result[:lock_version]
    render json: result, status: request.post? && operation.creates? ? :created : :ok
  end

  private
    def operation
      @operation ||= Cairn::Operations.find(params[:cairn_operation])
    end

    # The operation's parameters that were sent, as sent (a missing one is
    # left out; a null one is kept, so it can clear a date).
    def arguments
      operation.params.keys.each_with_object({}) do |name, found|
        key = [ name, operation.aliases[name] ].compact.find { |candidate| sent?(candidate) }
        found[name] = raw_sent(key) if key
      end.merge(precondition)
    end

    # ?format= is the operation's own; the route's format is always json.
    def sent?(name)
      name == :format ? request.query_parameters.key?("format") : params.key?(name)
    end

    def raw_sent(name)
      name == :format ? request.query_parameters["format"] : raw(name)
    end

    def if_match
      request.headers["If-Match"].presence unless request.headers["If-Match"].to_s.strip == "*"
    end

    def precondition
      if_match && operation.versioned ? { lock_version: if_match[ETAG, 1] } : {}
    end

    # An If-Match that is not one of Cairn's, or on something that has none, cannot match.
    def unmatched_etag?
      return false if if_match.nil? || (operation.versioned && if_match.match?(ETAG))

      render_error "If-Match does not match.", :precondition_failed
    end

    # The version, which If-Match takes, and a digest of the whole answer,
    # so a cached copy is out of date when, say, a comment is added.
    def etag(result)
      %("#{result[:lock_version]}-#{OpenSSL::Digest::SHA256.hexdigest(result.to_json).first(16)}")
    end

    def render_markdown(result)
      response.headers["ETag"] = etag(result)
      render body: result[:markdown], content_type: "text/markdown; charset=utf-8"
    end
end
