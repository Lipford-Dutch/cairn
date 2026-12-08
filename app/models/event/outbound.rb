# Tells a project's outbound webhooks (v0.4) about the events they asked for:
# a card added or moved, a to-do completed, a message posted, and an agent's
# work finished or failed. Sent once the event is committed.
module Event::Outbound
  extend ActiveSupport::Concern

  included do
    after_create_commit :send_to_webhooks, if: :sent_to_webhooks?
  end

  def webhook_data
    item = eventable
    data = { item: { type: eventable_type.underscore, id: eventable_id, title: item.try(:title) }, detail: detail,
      actor: actor && { id: actor.id, name: actor.name, kind: actor.kind } }
    data[:item][:column] = item.column.name if item.is_a?(Card)
    data[:work_request] = { id: work_request.id, status: work_request.status } if work_request
    data
  end

  private
    def sent_to_webhooks?
      Webhook.name_for(self).present? && project.webhooks.active.exists?
    end

    def send_to_webhooks
      Webhook.dispatch(project, Webhook.name_for(self), webhook_data)
    end
end
