# A project's GitHub connection (v0.4): the repository it follows, and making
# or rotating the secret GitHub signs its webhook with. The secret is shown
# once, on the Integrations page.
class GithubSettingsController < ApplicationController
  include ProjectScoped

  def update
    if @project.connect_github(repo: params.expect(project: [ :github_repo ])[:github_repo], by: Current.member)
      redirect_to project_webhooks_path(@project), notice: "GitHub repository saved.", status: :see_other
    else
      redirect_to project_webhooks_path(@project), alert: @project.errors.full_messages.to_sentence, status: :see_other
    end
  end

  def rotate
    secret = @project.rotate_github_secret!(by: Current.member)
    session[:revealed_secret] = { "kind" => "github", "id" => @project.id, "secret" => secret }
    redirect_to project_webhooks_path(@project), notice: "GitHub secret made. Paste it into GitHub now; it is not shown again.", status: :see_other
  end
end
