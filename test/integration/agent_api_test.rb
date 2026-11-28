require "test_helper"

# The HTTP API, driven as an agent through a card's life and the other
# things it can do. Refusals are in agent_api_refusals_test.rb.
class AgentApiTest < ActionDispatch::IntegrationTest
  setup do
    @agent = members(:pats_agent)
    @headers = bearer(agent_token_on(projects(:alpha)))
    @card = cards(:frame_walls)
  end

  test "a card's life: read it, comment, tick its steps, move it to done" do
    get "/api/projects", headers: @headers
    assert_response :ok
    assert_equal [ "Alpha Build" ], json["projects"].map { |project| project["name"] }

    get "/api/projects/#{projects(:alpha).id}", headers: @headers
    assert_response :ok
    columns = json["boards"].first["columns"]
    assert_equal [ "To do", "Doing", "Done" ], columns.map { |column| column["name"] }
    assert_includes columns.first["cards"].map { |card| card["id"] }, @card.id

    get "/api/cards/#{@card.id}", headers: @headers
    assert_response :ok
    assert_equal "Frame the walls", json["title"]
    steps = json["steps"]
    assert_equal 3, steps.size
    done_column = json["columns"].find { |column| column["name"] == "Done" }

    post "/api/cards/#{@card.id}/comments", headers: @headers, params: { body: "Starting on this.\n\nFirst <the plates>." }, as: :json
    assert_response :created
    assert_equal "Starting on this.\n\nFirst <the plates>.", json["body"]
    assert_equal "Builder Bot (Pat Person's agent)", json["author"]["name"]

    steps.reject { |step| step["completed"] }.each do |step|
      patch "/api/steps/#{step["id"]}", headers: @headers, params: { completed: true }, as: :json
      assert_response :ok
      assert json["completed"]
    end

    patch "/api/cards/#{@card.id}", headers: @headers, params: { column_id: done_column["id"], position: 0 }, as: :json
    assert_response :ok
    assert_equal "Done", json["column"]["name"]
    assert_equal 0, json["position"]

    @card.reload
    assert_equal columns(:alpha_done), @card.column
    assert @card.steps.all?(&:completed?)
    assert_equal @agent, @card.comments.last.author
    assert_equal "<p>Starting on this.</p><p>First &lt;the plates&gt;.</p>", @card.comments.last.body.body.to_html.squish.delete("\n").gsub(/>\s+</, "><")
  end

  test "creates a card on a board and edits it" do
    post "/api/boards/#{boards(:alpha_board).id}/cards", headers: @headers,
      params: { title: "Install windows", description: "Six of them.", column_id: columns(:alpha_doing).id }, as: :json
    assert_response :created
    assert_equal "Doing", json["column"]["name"]
    assert_equal "Six of them.", json["description"]
    card = Card.find(json["id"])
    assert_equal @agent, card.created_by

    patch "/api/cards/#{card.id}", headers: @headers, params: { title: "Install eight windows", assignee_ids: [ @agent.id ] }, as: :json
    assert_response :ok
    assert_equal "Install eight windows", json["title"]
    assert_equal [ @agent.id ], json["assignees"].map { |member| member["id"] }

    post "/api/cards/#{card.id}/steps", headers: @headers, params: { title: "Measure openings" }, as: :json
    assert_response :created
    assert_equal "Measure openings", card.steps.reload.sole.title
  end

  test "refuses an invalid card with the reason" do
    post "/api/boards/#{boards(:alpha_board).id}/cards", headers: @headers, params: { title: " " }, as: :json
    assert_response :unprocessable_entity
    assert_match(/Title/, json["error"])

    patch "/api/cards/#{@card.id}", headers: @headers, params: { column_id: columns(:beta_todo).id }, as: :json
    assert_response :not_found
  end

  test "to-dos: read, add, complete and reopen" do
    get "/api/todos/#{todos(:nails).id}", headers: @headers
    assert_response :ok
    assert_equal "Buy nails", json["title"]

    post "/api/todo_lists/#{todo_lists(:punch).id}/todos", headers: @headers, params: { title: "Order paint", notes: "White." }, as: :json
    assert_response :created
    assert_equal "White.", json["notes"]

    patch "/api/todos/#{todos(:nails).id}", headers: @headers, params: { completed: true }, as: :json
    assert_response :ok
    assert json["completed"]
    assert_equal @agent, todos(:nails).reload.completed_by

    patch "/api/todos/#{todos(:nails).id}", headers: @headers, params: { completed: false }, as: :json
    assert_not json["completed"]
  end

  test "comments on a to-do, a message and a note, and reads them" do
    message = Message.write(project: projects(:alpha), by: members(:person), title: "Kickoff", body: "<p>Hello</p>")
    note = Note.write(project: projects(:alpha), by: members(:person), title: "Specs", body: "<p>Studs at 16in</p>")

    { "todos" => todos(:nails), "messages" => message, "notes" => note }.each do |path, item|
      post "/api/#{path}/#{item.id}/comments", headers: @headers, params: { body: "Seen." }, as: :json
      assert_response :created
      assert_equal @agent, item.comments.reload.last.author
    end

    get "/api/messages/#{message.id}", headers: @headers
    assert_equal "Hello", json["body"]
    assert_equal [ "Seen." ], json["comments"].map { |comment| comment["body"] }
    get "/api/notes/#{note.id}", headers: @headers
    assert_equal "Studs at 16in", json["body"]
  end

  test "someone else's draft is not found" do
    draft = Note.write(project: projects(:alpha), by: members(:person), title: "Secret plan", body: "<p>Hush</p>", draft: true)

    get "/api/notes/#{draft.id}", headers: @headers
    assert_response :not_found
    post "/api/notes/#{draft.id}/comments", headers: @headers, params: { body: "Hi" }, as: :json
    assert_response :not_found
    get "/api/projects/#{projects(:alpha).id}", headers: @headers
    assert_not_includes json["notes"].map { |n| n["title"] }, "Secret plan"
  end

  test "lists what is assigned to the agent" do
    cards(:hang_doors).revise(by: members(:person), assignee_ids: [ @agent.id ])
    todos(:paint).revise(by: members(:person), assignee_ids: [ @agent.id ])
    steps(:layout).update!(assignee: @agent, completed_at: nil)
    cards(:beta_card).card_assignments.create!(member: @agent) # on a project it is not on

    get "/api/assignments", headers: @headers
    assert_response :ok
    assert_equal [ cards(:hang_doors).id ], json["cards"].map { |card| card["id"] }
    assert_equal [ todos(:paint).id ], json["todos"].map { |todo| todo["id"] }
    assert_equal [ steps(:layout).id ], json["steps"].map { |step| step["id"] }
  end

  private
    def json
      response.parsed_body
    end
end
