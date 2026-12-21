# A link a connected app made from its side (its link.created event) waits on
# the project's page until a team member who may change the project accepts
# it, or declines it, which takes it away and tells the app. A client, and
# anyone not on the team, gets not found.
class Link::AcceptancesController < ApplicationController
  include ProjectScoped

  before_action :set_link

  def create
    @link.accept!(by: Current.member)
    redirect_to project_path(@project), notice: "Accepted the link from #{@link.connection.name}.", status: :see_other
  end

  def destroy
    @link.decline!(by: Current.member)
    redirect_to project_path(@project), notice: "Declined the link from #{@link.connection.name}.", status: :see_other
  end

  private
    def set_link
      raise ActiveRecord::RecordNotFound unless access.team_on?(@project)

      @link = Link::ExternalLink.pending.find_by!(id: params[:linked_record_id], project: @project)
    end
end
