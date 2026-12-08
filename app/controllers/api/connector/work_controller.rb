# The connector API (docs/CONNECTOR-API.md): a person's connector takes the
# next request for their agents, reports it started and finished, and reads
# it to see a cancel. Everything is done by Cairn::Work::ConnectorApi.
class Api::Connector::WorkController < ActionController::API
  include ConnectorAuthentication

  RETRY_AFTER = 5 # seconds, when no waiting slot was free

  rescue_from ActiveRecord::RecordNotFound, with: ->(_error) { render_error "Not found.", :not_found }
  # Field names stay as sent (exit_status, not Exit_status).
  rescue_from Cairn::AgentApi::Invalid, with: ->(error) { render_error "#{error.message}.", :unprocessable_entity }
  rescue_from ActionDispatch::Http::Parameters::ParseError,
    with: ->(_error) { render_error "The request body is not valid JSON.", :bad_request }
  rescue_from WorkRequest::Conflict, with: :conflict
  rescue_from Cairn::Work::ConnectorApi::Revoked, with: :connector_token_stopped

  def take
    @connector_token.record_presence!(machine_name: request.headers["X-Cairn-Machine"].presence || params[:machine].presence)
    work = connector_api.next_work(params[:wait])
    if work
      render json: work
    else
      response.headers["Retry-After"] = RETRY_AFTER.to_s if connector_api.cut_short?
      head :no_content
    end
  end

  def show
    render json: connector_api.show(params[:id])
  end

  def started
    render json: connector_api.started(params[:id], params[:claim])
  end

  def finished
    render json: connector_api.finished(params[:id], params[:claim], params[:exit_status])
  end

  def progress
    render json: connector_api.progress(params[:id], params[:claim], params[:message], kind: params[:kind]), status: :created
  end

  private
    # The report is refused and the request is shown as it now stands.
    def conflict(error)
      render json: { error: "Refused: #{error.message}.", work: connector_api.show(params[:id]) }, status: :conflict
    end
end
