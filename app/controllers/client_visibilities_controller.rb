# Showing an item to the project's clients, or hiding it again (v0.4): a
# card, a to-do list, a message or a note. Only a team member who may change
# the item does it.
class ClientVisibilitiesController < ApplicationController
  include ProjectScoped

  def update
    item = find_item
    access.change!(item)
    visible = ActiveModel::Type::Boolean.new.cast(params[:visible])
    item.update!(visible_to_clients: visible)
    item.board.announce_change if item.is_a?(Card)
    notice = visible ? "Clients can now see this." : "Hidden from clients."
    redirect_back_or_to polymorphic_path([ @project, item ]), notice: notice, status: :see_other
  end

  private
    def find_item
      id = params[:item_id]
      case params[:item_type].to_s
      when "Card" then Card.in_project(@project).find(id)
      when "TodoList" then TodoList.where(project: @project).find(id)
      when "Message" then access.readable(@project.messages).find(id)
      when "Note" then access.readable(@project.notes).find(id)
      when "ProjectFile" then @project.project_files.not_trashed.find(id)
      when "ProjectLink" then @project.project_links.not_trashed.find(id)
      else raise ActiveRecord::RecordNotFound
      end.tap { |item| require_sight!(item) }
    end
end
