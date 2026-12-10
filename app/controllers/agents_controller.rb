# A person adding their own agents, and revoking an agent (its owner, or the
# install's owner). The token is shown once, on the page the add returns; it
# is never put in a redirect, the flash or the log.
class AgentsController < ApplicationController
  def create
    @agent, @token = Member.add_agent!(owner: Current.member, by: Current.member, **agent_params)
    response.headers["Cache-Control"] = "no-store"
    render :created, status: :created
  rescue ActiveRecord::RecordInvalid => error
    redirect_to profile_path, alert: error.record.errors.full_messages.to_sentence, status: :see_other
  end

  def rotate
    @agent = Member.agent.find(params[:id])
    @token = @agent.rotate_token!(by: Current.member)
    @rotated = true
    response.headers["Cache-Control"] = "no-store"
    render :created, status: :ok
  end

  def destroy
    agent = Member.agent.find(params[:id])
    agent.revoke!(by: Current.member)
    redirect_back_or_to profile_path, notice: "#{agent.name} is revoked.", status: :see_other
  end

  private
    def agent_params
      permitted = params.require(:agent).permit(:name, :read_only, project_ids: [])
      {
        name: permitted[:name],
        read_only: ActiveModel::Type::Boolean.new.cast(permitted[:read_only]) || false,
        project_ids: Array(permitted[:project_ids]).compact_blank
      }
    end
end
