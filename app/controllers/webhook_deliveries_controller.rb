# Delivery log and one-click replay for a project's outbound webhook.
class WebhookDeliveriesController < ApplicationController
  include ProjectScoped

  before_action :set_webhook

  def index
    @deliveries = @webhook.deliveries.recent.limit(50)
  end

  def replay
    delivery = @webhook.deliveries.find(params[:id])
    delivery.replay!(by: Current.member)
    redirect_to project_webhook_deliveries_path(@project, @webhook), notice: "Delivery queued for replay.", status: :see_other
  end

  private
    def set_webhook
      @webhook = @project.webhooks.find(params[:webhook_id])
    end
end
