require "test_helper"

# GitHub's signed webhook (v0.4): signatures checked in constant time with the
# project's secret, links kept in step, and a merged pull request moving its
# card to Done.
class GithubWebhookTest < ActionDispatch::IntegrationTest
  SECRET = "github-test-secret".freeze

  setup do
    @alpha = projects(:alpha)
    @alpha.update!(github_repo: "Lipford-Dutch/cairn", github_webhook_secret: SECRET)
    @card = cards(:frame_walls)
    @link = GithubLink.add(card: @card, url: "https://github.com/Lipford-Dutch/cairn/pull/52/files", by: members(:person))
  end

  def deliver(event, payload, secret: SECRET, signature: nil, project: @alpha)
    body = payload.to_json
    signature ||= "sha256=" + OpenSSL::HMAC.hexdigest("SHA256", secret, body)
    post github_webhook_path(project), params: body,
      headers: { "Content-Type" => "application/json", "X-GitHub-Event" => event, "X-Hub-Signature-256" => signature }
  end

  def pull_request(action:, merged: false, state: "open", number: 52, sha: "abc123")
    { action: action, repository: { full_name: "Lipford-Dutch/cairn" },
      pull_request: { number: number, title: "Add GitHub sync", state: state, merged: merged, head: { sha: sha } } }
  end

  test "a link is parsed into its repository, kind and number, and its address made plain" do
    assert @link.persisted?
    assert_equal [ "Lipford-Dutch/cairn", "pull_request", 52, "https://github.com/Lipford-Dutch/cairn/pull/52" ],
      [ @link.repo, @link.kind, @link.number, @link.url ]
    bad = GithubLink.add(card: @card, url: "https://evil.example.com/Lipford-Dutch/cairn/pull/1", by: members(:person))
    assert_not bad.persisted?
    assert_raises(NotAllowed) { GithubLink.add(card: cards(:beta_card), url: "https://github.com/a/b/issues/1", by: members(:person)) }
  end

  test "a missing or wrong signature is refused with 401 and changes nothing" do
    deliver("pull_request", pull_request(action: "closed", merged: true, state: "closed"), signature: "")
    assert_response :unauthorized
    deliver("pull_request", pull_request(action: "closed", merged: true, state: "closed"), secret: "wrong")
    assert_response :unauthorized
    deliver("pull_request", pull_request(action: "closed", merged: true, state: "closed"), signature: "sha256=" + "0" * 64)
    assert_response :unauthorized
    assert_equal "open", @link.reload.state
    assert_equal columns(:alpha_todo), @card.reload.column
  end

  test "a project with no secret, or no such project, is refused alike" do
    @alpha.update!(github_webhook_secret: nil)
    deliver("ping", { zen: "Hi" })
    assert_response :unauthorized
    post "/webhooks/github/999999", params: "{}", headers: { "Content-Type" => "application/json", "X-Hub-Signature-256" => "sha256=00" }
    assert_response :unauthorized
  end

  test "a body signed for one project is refused by another" do
    projects(:beta).update!(github_webhook_secret: "beta-secret")
    deliver("pull_request", pull_request(action: "closed", merged: true, state: "closed"), project: projects(:beta))
    assert_response :unauthorized
  end

  test "ping answers pong" do
    deliver("ping", { zen: "Keep it logically awesome." })
    assert_response :success
    assert response.parsed_body["pong"]
  end

  test "an edited pull request updates the link's title" do
    deliver("pull_request", pull_request(action: "edited"))
    assert_response :success
    assert_equal "Add GitHub sync", @link.reload.title
    assert_equal "abc123", @link.head_sha
  end

  test "a merged pull request moves its card to Done with an event naming no one" do
    assert_difference -> { Event.where(action: "moved").count } do
      deliver("pull_request", pull_request(action: "closed", merged: true, state: "closed"))
    end
    assert_response :success
    assert_equal "merged", @link.reload.state
    assert_equal columns(:alpha_done), @card.reload.column
    event = Event.where(action: "moved").last
    assert_nil event.actor
    assert_equal "Done", event.detail

    sign_in_as members(:person)
    get project_activity_path(@alpha)
    assert_match "moved to Done when its pull request merged", response.body
  end

  test "a pull request closed without merging, or one that does not complete its card, leaves the card" do
    deliver("pull_request", pull_request(action: "closed", state: "closed"))
    assert_equal "closed", @link.reload.state
    assert_equal columns(:alpha_todo), @card.reload.column

    @link.update!(auto_complete: false, state: "open")
    deliver("pull_request", pull_request(action: "closed", merged: true, state: "closed"))
    assert_equal "merged", @link.reload.state
    assert_equal columns(:alpha_todo), @card.reload.column
  end

  test "reopening sets the link open again" do
    @link.update!(state: "closed")
    deliver("pull_request", pull_request(action: "reopened"))
    assert_equal "open", @link.reload.state
  end

  test "issues update linked issues" do
    issue = GithubLink.add(card: @card, url: "https://github.com/Lipford-Dutch/cairn/issues/7", by: members(:person))
    deliver("issues", { action: "closed", repository: { full_name: "Lipford-Dutch/cairn" }, issue: { number: 7, title: "Bug", state: "closed" } })
    assert_equal [ "closed", "Bug" ], [ issue.reload.state, issue.title ]
  end

  test "check suites and statuses set whether checks pass" do
    deliver("check_suite", { action: "completed", repository: { full_name: "Lipford-Dutch/cairn" },
      check_suite: { status: "completed", conclusion: "success", head_sha: "x", pull_requests: [ { number: 52 } ] } })
    assert_equal "passing", @link.reload.ci_status
    assert_equal "#52 · Open · CI passing", @link.label

    @link.update!(head_sha: "def456")
    deliver("status", { state: "failure", sha: "def456", repository: { full_name: "Lipford-Dutch/cairn" } })
    assert_equal "failing", @link.reload.ci_status
  end

  test "a signed delivery with the wrong shape changes nothing and is no server error" do
    [ [], "text", nil, 5 ].each do |odd|
      deliver "pull_request", pull_request(action: "edited").merge(repository: odd)
      assert_response :success, odd.inspect
    end
    [ true, [ 1 ], "52", nil ].each do |odd|
      deliver "pull_request", pull_request(action: "edited", number: odd)
      assert_response :success, odd.inspect
      deliver "issues", { action: "edited", repository: { full_name: "Lipford-Dutch/cairn" }, issue: { number: odd } }
      assert_response :success, odd.inspect
      assert_nil @link.reload.title, odd.inspect
    end
    payload = pull_request(action: "edited")
    payload[:pull_request][:head] = [ "abc123" ]
    deliver "pull_request", payload
    assert_response :success
    assert_equal "Add GitHub sync", @link.reload.title
  end

  test "a delivery for another repository changes nothing" do
    deliver("pull_request", pull_request(action: "closed", merged: true, state: "closed").merge(repository: { full_name: "someone/else" }))
    assert_response :success
    assert_equal "open", @link.reload.state
  end

  test "the card page shows the link and its status, and the board tile a compact chip" do
    sign_in_as members(:person)
    get project_card_path(@alpha, @card)
    assert_select "#github-links .gh-chip", text: /#52 · Open/
    get project_board_path(@alpha, boards(:alpha_board))
    assert_select "##{ActionView::RecordIdentifier.dom_id(@card)} .gh-chip--compact"
  end

  test "a team member links and unlinks a pull request on the card page" do
    sign_in_as members(:person)
    assert_difference -> { @card.github_links.count } do
      post project_card_github_links_path(@alpha, @card), params: { github_link: { url: "https://github.com/Lipford-Dutch/cairn/pull/53" } }
    end
    link = @card.github_links.last
    assert_difference -> { @card.github_links.count }, -1 do
      delete project_card_github_link_path(@alpha, @card, link)
    end
  end

  test "the secret is made on the Integrations page and shown once" do
    sign_in_as members(:person)
    post rotate_project_github_settings_path(@alpha)
    secret = @alpha.reload.github_webhook_secret
    assert_not_equal SECRET, secret
    follow_redirect!
    assert_select "input[value=?]", secret
    get project_webhooks_path(@alpha)
    assert_select "input[value=?]", secret, count: 0
  end

  test "a trashed card's pull request merging leaves it in the trash" do
    @card.trash!(by: members(:person))
    assert_no_difference -> { Event.where(action: "moved").count } do
      deliver("pull_request", pull_request(action: "closed", merged: true, state: "closed"))
    end
    assert_response :success
    assert_equal "merged", @link.reload.state
    assert_nil @card.reload.position
    assert_equal columns(:alpha_todo), @card.column
  end

  test "a card moved to another project is kept in step by that project's webhook, and not by the old one's" do
    gamma = Project.start(by: members(:person), name: "Gamma")
    gamma.update!(github_webhook_secret: SECRET)
    board = Board.start(project: gamma, by: members(:person), name: "Gamma Board")
    Card::Transfer.new(card: @card, column: board.columns.first, by: members(:person)).call
    assert_equal gamma, @link.reload.project

    deliver("pull_request", pull_request(action: "closed", merged: true, state: "closed"))
    assert_response :success
    assert_equal "open", @link.reload.state

    deliver("pull_request", pull_request(action: "closed", merged: true, state: "closed"), project: gamma)
    assert_response :success
    assert_equal "merged", @link.reload.state
    assert_equal board.columns.last, @card.reload.column
  end
end
