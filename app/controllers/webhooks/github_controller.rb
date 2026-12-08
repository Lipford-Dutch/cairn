# GitHub's webhook for a project (v0.4): POST /webhooks/github/:project_id.
# No session and no CSRF token: GitHub proves itself by signing the body with
# the project's secret (X-Hub-Signature-256). A missing project, a project
# with no secret, and a missing or wrong signature all answer 401 alike, so
# the endpoint says nothing about which projects exist.
class Webhooks::GithubController < ActionController::API
  MAX_BODY = 5.megabytes

  def create
    project = Project.find_by(id: params[:project_id].to_s[/\A\d+\z/])
    body = request.raw_post.to_s
    unless project && body.bytesize <= MAX_BODY && project.github_signature_valid?(body, request.headers["X-Hub-Signature-256"])
      return render(json: { error: "Invalid signature." }, status: :unauthorized)
    end

    event = request.headers["X-GitHub-Event"].to_s
    return render(json: { ok: true, pong: true }) if event == "ping"
    return render(json: { ok: true, ignored: "archived project" }) if project.archived?

    links = GithubLink::Sync.new(project, event, payload_from(body)).apply
    render json: { ok: true, updated: links.size }
  rescue JSON::ParserError
    render json: { error: "The body is not JSON." }, status: :bad_request
  end

  private
    # GitHub sends JSON, or a form with the JSON in "payload".
    def payload_from(body)
      if request.media_type == "application/x-www-form-urlencoded"
        JSON.parse(Rack::Utils.parse_query(body)["payload"].to_s)
      else
        JSON.parse(body)
      end
    end
end
