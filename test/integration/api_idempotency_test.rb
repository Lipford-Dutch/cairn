require "test_helper"

# Idempotency-Key and who may start a project, on POST /api/projects: the
# call a peer makes to open a project should be safe to send twice, and
# open only to whom Access#create_project? allows.
class ApiIdempotencyTest < ActionDispatch::IntegrationTest
  setup do
    @agent = members(:pats_agent)
    @agent.update!(create_project: true)
    @token = agent_token_on(projects(:alpha))
  end

  test "a project started with a key is started once; sent again it is answered the same" do
    assert_difference -> { Project.count }, 1 do
      start({ name: "Kitchen", description: "Gut and refit" }, key: "kitchen-1")
      assert_response :created
      @first = response.parsed_body
      assert_nil response.headers["Idempotency-Replayed"]

      start({ description: "Gut and refit", name: "Kitchen" }, key: "kitchen-1")
    end
    assert_response :created
    assert_equal "true", response.headers["Idempotency-Replayed"]
    assert_equal @first, response.parsed_body
    assert_equal [ @agent, members(:person) ].map(&:id).sort, Project.find(@first["id"]).members.map(&:id).sort
  end

  test "the same key with something else is refused with 422 and starts nothing" do
    start({ name: "Kitchen" }, key: "k")
    assert_no_difference -> { Project.count } do
      start({ name: "Bathroom" }, key: "k")
    end
    assert_response :unprocessable_entity
    assert_match(/different request/, response.parsed_body["error"])
    assert_nil response.headers["Idempotency-Replayed"]

    assert_no_difference -> { Project.count } do
      post "/api/projects", headers: bearer(@token).merge("Idempotency-Key" => "k"), params: { name: "Kitchen" }, as: :json
    end
    assert_response :created, "the first request's own content still replays"
  end

  test "while the first is still running, the same request is a 409 conflict" do
    IdempotencyKey.create!(access_token: AccessToken.authenticate(@token), key: "k",
      fingerprint: IdempotencyKey.fingerprint("POST", "/api/projects", [ {}, { "name" => "Kitchen" }, nil ]))
    assert_no_difference -> { Project.count } do
      start({ name: "Kitchen" }, key: "k")
    end
    assert_response :conflict
    assert_match(/still running/, response.parsed_body["error"])
  end

  test "a key is the token's own: another token, even the same agent's, does not see it" do
    start({ name: "Kitchen" }, key: "shared")
    first = response.parsed_body["id"]

    [ AgentToken.issue!(@agent), personal_token(members(:person), "manage") ].each do |other|
      assert_difference -> { Project.count }, 1 do
        post "/api/projects", headers: bearer(other).merge("Idempotency-Key" => "shared"), params: { name: "Kitchen" }, as: :json
      end
      assert_response :created
      assert_nil response.headers["Idempotency-Replayed"]
      assert_not_equal first, response.parsed_body["id"]
    end
  end

  test "a refused start keeps no key, so the same key works once allowed" do
    @agent.update!(create_project: false)
    start({ name: "Kitchen" }, key: "k")
    assert_response :forbidden
    assert_equal 0, IdempotencyKey.count

    @agent.update!(create_project: true)
    start({ name: "Kitchen" }, key: "k")
    assert_response :created
  end

  test "a token without the scope is refused before any key is kept" do
    read_only = agent_token_on(projects(:alpha), read_only: true)
    post "/api/projects", headers: bearer(read_only).merge("Idempotency-Key" => "k"), params: { name: "Kitchen" }, as: :json
    assert_response :forbidden
    assert_equal 0, IdempotencyKey.count

    pat = personal_token(members(:person), "write")
    post "/api/projects", headers: bearer(pat).merge("Idempotency-Key" => "k"), params: { name: "Kitchen" }, as: :json
    assert_response :forbidden
    assert_match(/manage scope/, response.parsed_body["error"])
  end

  test "who may start a project over the API" do
    assert_no_difference -> { Project.count } do
      # An agent whose owner did not switch it on.
      @agent.update!(create_project: false)
      start({ name: "x" }, key: nil)
      assert_response :forbidden

      # A client-only person, even with the manage scope.
      client = Member.create!(name: "Client Only", email_address: "client-only@example.com", password: "password123")
      projects(:alpha).memberships.create!(member: client, role: "client")
      post "/api/projects", headers: bearer(personal_token(client, "manage")), params: { name: "x" }, as: :json
      assert_response :forbidden
    end

    # A team person with the manage scope may, and is put on it.
    post "/api/projects", headers: bearer(personal_token(members(:person), "manage")), params: { name: "Pat's" }, as: :json
    assert_response :created
    assert_equal [ members(:person).id ], Project.find(response.parsed_body["id"]).members.map(&:id)

    # A name is required.
    @agent.update!(create_project: true)
    start({ name: " " }, key: "blank")
    assert_response :unprocessable_entity
    assert_equal 0, IdempotencyKey.where(key: "blank").count
  end

  private
    def start(params, key:)
      headers = bearer(@token)
      headers = headers.merge("Idempotency-Key" => key) if key
      post "/api/projects", headers: headers, params: params, as: :json
    end
end
