# A project's Integrations page (v0.4): its GitHub repository and webhook
# secret, and its outbound webhooks — adding, pausing, rotating a secret and
# removing them. A secret is shown once, on the page after it is made.
class WebhooksController < ApplicationController
  include ProjectScoped

  before_action :set_webhook, only: %i[ update destroy rotate ping ]

  def index
    @webhooks = @project.webhooks.includes(:created_by).order(:id)
    @webhook = Webhook.new(events: Webhook::EVENTS.first(2))
    @revealed = session.delete(:revealed_secret)
  end

  def create
    @webhook, secret = Webhook.add(project: @project, by: Current.member, **webhook_params)
    if @webhook.persisted?
      reveal("webhook", @webhook.id, secret)
      redirect_to project_webhooks_path(@project), notice: "Webhook added. Copy its secret now; it is not shown again.", status: :see_other
    else
      @webhooks = @project.webhooks.includes(:created_by).order(:id)
      render :index, status: :unprocessable_entity
    end
  end

  def update
    if @webhook.revise(by: Current.member, **webhook_params)
      redirect_to project_webhooks_path(@project), notice: "Webhook saved.", status: :see_other
    else
      redirect_to project_webhooks_path(@project), alert: @webhook.errors.full_messages.to_sentence, status: :see_other
    end
  end

  def rotate
    reveal("webhook", @webhook.id, @webhook.rotate_secret!(by: Current.member))
    redirect_to project_webhooks_path(@project), notice: "New secret made. Copy it now; the old one no longer signs.", status: :see_other
  end

  def ping
    @webhook.ping!(by: Current.member)
    redirect_to project_webhooks_path(@project), notice: "Test ping queued for #{@webhook.url}.", status: :see_other
  end

  def destroy
    @webhook.remove(by: Current.member)
    redirect_to project_webhooks_path(@project), notice: "Webhook removed.", status: :see_other
  end

  private
    def set_webhook
      @webhook = @project.webhooks.find(params[:id])
    end

    def webhook_params
      permitted = params.expect(webhook: [ :url, :active, events: [] ]).to_h.symbolize_keys
      permitted[:active] = ActiveModel::Type::Boolean.new.cast(permitted[:active]) if permitted.key?(:active)
      permitted
    end

    def reveal(kind, id, secret)
      session[:revealed_secret] = { "kind" => kind, "id" => id, "secret" => secret }
    end
end
