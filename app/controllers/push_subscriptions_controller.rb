# Turning push on for this device (the page's script posts the browser's
# subscription as JSON) and removing a device from the list. Only your own
# devices are found.
class PushSubscriptionsController < ApplicationController
  def create
    subscription = PushSubscription.register(session: Current.session, user_agent: request.user_agent,
      endpoint: params[:endpoint], p256dh: params.dig(:keys, :p256dh), auth: params.dig(:keys, :auth))
    if subscription.persisted? && subscription.errors.empty?
      head :created
    else
      render json: { errors: subscription.errors.full_messages }, status: :unprocessable_entity
    end
  end

  def destroy
    Current.member.push_subscriptions.find(params[:id]).destroy
    redirect_to notification_settings_path, notice: "That device no longer gets push.", status: :see_other
  end
end
