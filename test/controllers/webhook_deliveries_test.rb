require "test_helper"

class WebhookDeliveriesTest < ActionDispatch::IntegrationTest
  setup do
    @alpha = projects(:alpha)
    @pat = members(:person)
    @webhook, = Webhook.add(project: @alpha, by: @pat, url: "https://example.com/hooks/cairn", events: [ "card.moved" ])
  end

  test "team member can send a test ping from the webhooks page" do
    sign_in_as @pat

    assert_enqueued_with(job: DeliverWebhookJob) do
      post ping_project_webhook_path(@alpha, @webhook)
    end
    assert_redirected_to project_webhooks_path(@alpha)
    assert_equal "webhook.ping", enqueued_jobs.last[:args][1]
  end

  test "delivery log shows attempts and replays a failed delivery" do
    @webhook.record_delivery(
      status: 500, error: "500 Internal Server Error", response_snippet: "boom",
      event: "card.moved", delivery_id: "deliv-1", attempt: 1,
      payload_json: { event: "card.moved", item: { id: 42 } }.to_json
    )
    failed = @webhook.deliveries.last

    @webhook.record_delivery(
      status: 204, error: nil,
      event: "card.moved", delivery_id: "deliv-2", attempt: 1,
      payload_json: { event: "card.moved", item: { id: 43 } }.to_json
    )

    sign_in_as @pat
    get project_webhook_deliveries_path(@alpha, @webhook)
    assert_response :ok
    assert_select "#webhook-deliveries li", 2
    assert_select "##{ActionView::RecordIdentifier.dom_id(failed)} form[action='#{replay_project_webhook_delivery_path(@alpha, @webhook, failed)}']"

    assert_enqueued_with(job: DeliverWebhookJob) do
      post replay_project_webhook_delivery_path(@alpha, @webhook, failed)
    end
    assert_redirected_to project_webhook_deliveries_path(@alpha, @webhook)
    assert_equal "card.moved", enqueued_jobs.last[:args][1]
    assert_equal "card.moved", enqueued_jobs.last[:args][2]["event"]
    assert_equal 42, enqueued_jobs.last[:args][2].dig("item", "id")
  end
end
