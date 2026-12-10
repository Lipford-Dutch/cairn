# What a member's token can do here, for a program to read: the OpenAPI
# document, and SKILL.md, for Cairn or for one project.
class Api::GuidesController < Api::BaseController
  def openapi
    render json: Cairn::Operations::OpenApi.document(base_url: request.base_url)
  end

  def skill
    project = agent_api.find("project", params[:project_id]) if params[:project_id]
    render body: Cairn::Skill.new(agent_api, project: project).to_s, content_type: "text/markdown; charset=utf-8"
  end
end
