# Starting an agent already assigned to a card or to-do, from the item's
# page (M9), for someone who may start it: when whoever assigned it could
# not, or to go again. The item is found through the projects the member can
# see, so anyone else's is not found.
class WorkRequestsController < ApplicationController
  ITEMS = { "card" => ->(ids) { Card.joins(:board).where(boards: { project_id: ids }) },
    "todo" => ->(ids) { Todo.joins(:todo_list).where(todo_lists: { project_id: ids }) } }.freeze

  def create
    scope = ITEMS.fetch(params[:item_type]) { raise ActiveRecord::RecordNotFound }
    item = scope.call(access.projects.select(:id)).find(params[:item_id])
    agent = item.assignees.agent.find(params[:agent_id])
    item.start_agent!(agent, by: Current.member)
    redirect_to item.work_path, notice: page_notice("#{agent.name} is asked to start."), status: :see_other
  rescue WorkRequest::Conflict => error
    redirect_to item.work_path, alert: "Not started: #{error.message}.", status: :see_other
  end
end
