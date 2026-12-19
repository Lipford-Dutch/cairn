# The chips for records a project, card or to-do is linked to in connected
# apps (Link v1, SPEC §11.3, §12.2, §12.5), such as the deal a project was
# started from, the chat room it is linked to, or the chat message a card
# was sent from. Loaded after the page, so a slow peer never holds it up, and
# shown to the project's team only: a client gets not found, here as on
# every other route (ProjectScoped). A team member who may change the
# project links it to a chat room by the room's address, or unlinks it.
class Projects::LinkedRecordsController < ApplicationController
  include ProjectScoped

  before_action :require_team

  def show
    if (item = linked_item)
      links = Link::ExternalLink.on_item(item).to_a
      Link::RemotePreviews.refresh(links)
      render partial: "link/item_records", locals: { project: @project, item: item, links: links, frame: true }
    else
      links = Link::ExternalLink.linked_to(@project).to_a
      Link::RemotePreviews.refresh(links)
      render partial: "projects/linked_records", locals: { project: @project, links: links, frame: true }
    end
  end

  def create
    link = Link::RoomLink.new(@project, by: Current.member).link!(params[:url])
    redirect_to project_path(@project), notice: "Linked the project to #{link.title.presence || "the chat room"}.", status: :see_other
  rescue Link::RoomLink::Failed => error
    redirect_to project_path(@project), alert: error.message, status: :see_other
  end

  def destroy
    link = Link::ExternalLink.find_by!(id: params[:id], project: @project)
    Link::RoomLink.new(@project, by: Current.member).unlink!(link)
    redirect_to project_path(@project), notice: "Unlinked the chat room.", status: :see_other
  end

  private
    def require_team
      raise ActiveRecord::RecordNotFound unless access.team_on?(@project)
    end

    def linked_item
      item = if params[:card_id].present?
        Card.in_project(@project).find(params[:card_id])
      elsif params[:todo_id].present?
        Todo.joins(:todo_list).where(todo_lists: { project_id: @project.id }).find(params[:todo_id])
      end
      require_sight!(item) if item
      item
    end
end
