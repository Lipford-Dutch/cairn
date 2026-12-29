require "test_helper"

class AccessTokensControllerTest < ActionDispatch::IntegrationTest
  setup { sign_in_as members(:person) }

  test "a client-only member can find and revoke an earlier token on their profile" do
    client = Member.create!(name: "Clara", email_address: "clara@example.com", password: "password123")
    token, secret = AccessToken.issue_personal!(client, name: "Old reader", by: client)
    projects(:alpha).memberships.create!(member: client, role: "client")
    sign_in_as client

    get profile_path
    assert_select "#access-tokens", /Old reader/
    assert_select "form[action=?]", access_token_path(token)
    assert_select "#access-token-form, form[action=?]", rotate_access_token_path(token), count: 0
    assert_not_includes response.body, secret
    post rotate_access_token_path(token)
    assert_response :forbidden
    assert_not token.reload.revoked?

    delete access_token_path(token)
    assert_redirected_to profile_path
    follow_redirect!
    assert_response :success
    assert_select "#access-tokens", count: 0
    assert_nil AccessToken.authenticate(secret)
  end

  test "anyone signed in makes their own, shown once, with what to paste" do
    get agents_path
    assert_select "input[name='access_token[scopes][]'][value=write][checked]"
    assert_select "input[name='access_token[scopes][]'][value=start_agents]:not([checked])"
    assert_select "input[name='access_token[scopes][]'][value=manage]:not([checked])"

    post access_tokens_path, params: { access_token: { name: "n8n", scopes: [ "write" ] } }
    assert_response :created
    assert_equal "no-store", response.headers["Cache-Control"]
    secret = css_select("#access-token").text
    assert_equal members(:person), AccessToken.authenticate(secret).member
    %w[ claude codex mcpServers CAIRN_TOKEN curl ].each { |word| assert_match(/#{word}/, css_select("#token-snippets").to_s) }

    get agents_path
    assert_select "#access-tokens", /n8n/
    assert_not_includes response.body, secret
  end

  test "one with no name or no scopes" do
    post access_tokens_path, params: { access_token: { name: "" } }
    assert_redirected_to agents_path(anchor: "access-tokens")
    post access_tokens_path, params: { access_token: { name: "reader" } }
    assert_response :created
    assert_equal [ "read" ], AccessToken.last.granted_scopes
  end

  test "it is rotated and revoked by its person alone" do
    record, secret = AccessToken.issue_personal!(members(:person), name: "n8n", by: members(:person))
    sign_in_as members(:teammate)
    post rotate_access_token_path(record)
    assert_response :not_found
    delete access_token_path(record)
    assert_response :not_found

    sign_in_as members(:person)
    post rotate_access_token_path(record)
    assert_response :ok
    assert_nil AccessToken.authenticate(secret)
    renewed = css_select("#access-token").text
    delete access_token_path(AccessToken.authenticate(renewed))
    assert_redirected_to agents_path(anchor: "access-tokens")
    assert_nil AccessToken.authenticate(renewed)
  end

  test "an agent's token is not among them" do
    AgentToken.issue!(members(:pats_agent))
    delete access_token_path(AccessToken.last)
    assert_response :not_found
  end

  test "a person who is not signed in is asked to" do
    reset!
    get agents_path
    assert_redirected_to new_session_path
  end

  test "an agent's owner alone lets it start projects" do
    agent = members(:pats_agent)
    patch agent_path(agent), params: { agent: { create_project: true } }
    assert agent.reload.create_project?
    sign_in_as members(:teammate)
    patch agent_path(agent), params: { agent: { create_project: false } }
    assert agent.reload.create_project?
  end

  test "a new agent may not start projects unless it is asked for" do
    post agents_path, params: { agent: { name: "New Bot" } }
    assert_not Member.agent.last.create_project?
    post agents_path, params: { agent: { name: "Newer Bot", create_project: "1" } }
    assert Member.agent.last.create_project?
  end
end
