# Per-item subscribe and mute toggle for cards, to-dos, messages, and notes.
class SubscriptionsController < ApplicationController
  include ProjectScoped

  def update
    @subscribable = find_subscribable
    Subscription.toggle(subscribable: @subscribable, by: Current.member, subscribed: params[:subscribed])

    respond_to do |format|
      format.turbo_stream do
        render turbo_stream: turbo_stream.replace(
          helpers.dom_id(@subscribable, :subscription),
          partial: "subscriptions/toggle",
          locals: { subscribable: @subscribable.reload, project: @project }
        )
      end
      format.html { redirect_to polymorphic_path([ @project, @subscribable ]), status: :see_other }
    end
  end

  private
    def find_subscribable
      case params[:subscribable_type].to_s
      when "Card" then Card.in_project(@project).find(params[:subscribable_id])
      when "Todo" then Todo.in_project(@project).find(params[:subscribable_id])
      when "Message" then access.readable(@project.messages).find(params[:subscribable_id])
      when "Note" then access.readable(@project.notes).find(params[:subscribable_id])
      when "CalendarEvent" then @project.calendar_events.find(params[:subscribable_id])
      else raise ActiveRecord::RecordNotFound
      end
    end
end
