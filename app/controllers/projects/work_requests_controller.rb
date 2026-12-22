# Re-running an agent on an item with an optional note (v0.4): posts the note
# as a comment on the item (when given) and immediately queues a new work
# request for the agent. Scoped to the project via ProjectScoped.
class Projects::WorkRequestsController < ApplicationController
  include ProjectScoped

  ITEMS = {
    "card" => ->(project) { Card.in_project(project) },
    "todo" => ->(project) { Todo.in_project(project) }
  }.freeze

  def rerun
    scope = ITEMS.fetch(params[:item_type].to_s) { raise ActiveRecord::RecordNotFound }
    item = scope.call(@project).find(params[:item_id])
    access.change!(item)

    agent = item.assignees.agent.find(params[:agent_id])
    raise NotAllowed, "only its owner, or someone they allow, starts #{agent.name}" unless access.start?(agent)

    note = params[:note].to_s.strip.presence
    if note
      comment = item.comment(by: Current.member, body: helpers.simple_format(note))
      unless comment.persisted?
        redirect_to item.work_path, alert: comment.errors.full_messages.to_sentence, status: :see_other
        return
      end
    end

    item.start_agent!(agent, by: Current.member, note: note)
    redirect_to item.work_path, notice: page_notice("#{agent.name} is asked to run again."), status: :see_other
  rescue WorkRequest::Conflict => error
    redirect_to item.work_path, alert: "Not started: #{error.message}.", status: :see_other
  end
end
