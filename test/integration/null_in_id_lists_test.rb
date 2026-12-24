require "test_helper"

# A null in a list of ids is a mistake, so it is refused and nothing changes,
# through the HTTP API and MCP alike; only [] clears. Rails takes nulls out of
# a JSON body's lists before a controller reads them, so [null] looks like [].
class NullInIdListsTest < ActionDispatch::IntegrationTest
  NULLS = { "[null]" => ->(_id) { [ nil ] }, "[id, null]" => ->(id) { [ id, nil ] } }.freeze

  # One operation's list: its path, what else it needs, an id it takes, what
  # the list reads as after (nil when it only picks what to change), and the
  # status [] gets.
  Case = Data.define(:operation, :list, :verb, :path, :key, :others, :id, :read, :empty)

  setup do
    @project = projects(:alpha)
    @pat, @sam = members(:person), members(:teammate)
    @walls, @doors, @nails = cards(:frame_walls), cards(:hang_doors), todos(:nails)
    @project.memberships.find_or_create_by!(member: members(:pats_agent))
    @headers = bearer(personal_token(@pat, "write", "manage"))

    @doors.revise(by: @pat, assignee_ids: [ @pat.id ], blocked_by_ids: [ @walls.id ])
    @nails.revise(by: @pat, assignee_ids: [ @pat.id ])
    @event = CalendarEvent.schedule(project: @project, by: @pat, title: "Pour", starts_at: 1.day.from_now, ends_at: 2.days.from_now, attendee_ids: [ @pat.id ])
    @check_in = CheckIn.start(project: @project, by: @pat, question: "Done?", participant_ids: [ @pat.id ])
  end

  test "every operation that takes a list of ids is here" do
    taking = Cairn::Operations.all.flat_map do |operation|
      operation.params.filter_map { |name, schema| [ operation.name, name ] if schema[:type] == "array" && schema.dig(:items, :type) == "integer" }
    end
    assert_equal taking.sort, cases.map { |one| [ one.operation, one.list ] }.sort
  end

  test "the HTTP API refuses a null in a list of ids and changes nothing" do
    wrong = cases.flat_map do |one|
      NULLS.filter_map do |shown, list|
        before = state
        request_to(one, list.(one.id))
        answer = [ response.status, response.parsed_body["error"] ]
        "#{one.operation} #{one.list} #{shown}: #{answer.inspect}, #{state == before ? "unchanged" : "CHANGED"}" unless
          answer == [ 422, "#{one.list.to_s.upcase_first} must be a list of ids" ] && state == before
      end
    end
    assert_empty wrong, wrong.join("\n")
  end

  test "MCP refuses a null in a list of ids and changes nothing" do
    cases.each do |one|
      NULLS.each do |shown, list|
        before = state
        answer = call_tool(one, list.(one.id))
        assert answer["error"] || answer.dig("result", "isError"), "#{one.operation} #{shown}: #{answer}"
        assert_match one.list.to_s, answer.to_s
        assert_equal before, state, "#{one.operation} #{shown}"
      end
    end
  end

  test "an empty list is taken as before" do
    cases.each do |one|
      request_to(one, [])
      assert_equal one.empty, response.status, "#{one.operation} #{one.list}: #{response.body}"
      assert_empty one.read.call, "#{one.operation} #{one.list}" if one.read
    end
  end

  test "a list of ids is set" do
    cases.each do |one|
      request_to(one, [ one.id ])
      assert_response :success, "#{one.operation} #{one.list}: #{response.body}"
      assert_equal [ one.id ], one.read.call, "#{one.operation} #{one.list}" if one.read
    end
  end

  test "a card keeps its blockers and assignees when sent [null]" do
    %w[ blocked_by_ids assignee_ids ].each do |list|
      patch "/api/cards/#{@doors.id}", params: %({"#{list}":[null]}), headers: @headers.merge("Content-Type" => "application/json")
      assert_response :unprocessable_entity
      assert_equal({ "error" => "#{list.upcase_first} must be a list of ids" }, response.parsed_body)
      assert_equal [ [ @walls.id ], [ @pat.id ] ], [ @doors.reload.blocker_ids, @doors.assignee_ids ]
    end
  end

  test "a list in the address or a form is read as before" do
    patch "/api/cards/#{@doors.id}?assignee_ids[]=#{@sam.id}", params: { assignee_ids: [ nil ] }, as: :json, headers: @headers
    assert_response :ok
    assert_equal [ @sam.id ], @doors.reload.assignee_ids, "the address wins over the body"

    patch "/api/cards/#{@doors.id}", params: { assignee_ids: [ @pat.id ] }, headers: @headers
    assert_response :ok
    assert_equal [ @pat.id ], @doors.reload.assignee_ids
  end

  private
    def cases
      events, check_ins = "projects/#{@project.id}/calendar_events", "projects/#{@project.id}/check_ins"
      time = { title: "Walk", starts_at: "2026-12-25T09:00", ends_at: "2026-12-25T10:00" }
      card, list = { card_id: @doors.id }, { todo_list_id: @nails.todo_list_id }
      [
        Case.new("update_card", :assignee_ids, :patch, "cards/#{@doors.id}", card, {}, @sam.id, -> { @doors.reload.assignee_ids }, 200),
        Case.new("update_card", :blocked_by_ids, :patch, "cards/#{@doors.id}", card, {}, cards(:pour_footing).id, -> { @doors.reload.blocker_ids }, 200),
        Case.new("change_cards", :card_ids, :post, "boards/#{@walls.board_id}/cards/bulk", { board_id: @walls.board_id }, { change: "priority", priority: "high" }, @walls.id, nil, 422),
        Case.new("create_todo", :assignee_ids, :post, "todo_lists/#{@nails.todo_list_id}/todos", list, { title: "Walk" }, @sam.id, -> { Todo.last.assignee_ids }, 201),
        Case.new("update_todo", :assignee_ids, :patch, "todos/#{@nails.id}", { todo_id: @nails.id }, {}, @sam.id, -> { @nails.reload.assignee_ids }, 200),
        Case.new("change_todos", :todo_ids, :post, "todo_lists/#{@nails.todo_list_id}/todos/bulk", list, { change: "complete" }, @nails.id, nil, 422),
        Case.new("create_calendar_event", :attendee_ids, :post, events, { project_id: @project.id }, time, @sam.id, -> { CalendarEvent.last.attendee_ids }, 201),
        Case.new("update_calendar_event", :attendee_ids, :patch, "calendar_events/#{@event.id}", { calendar_event_id: @event.id }, {}, @sam.id, -> { @event.reload.attendee_ids }, 200),
        Case.new("create_check_in", :participant_ids, :post, check_ins, { project_id: @project.id }, { question: "Walk?" }, @sam.id, -> { CheckIn.last.participant_ids }, 201),
        Case.new("update_check_in", :participant_ids, :patch, "check_ins/#{@check_in.id}", { check_in_id: @check_in.id }, {}, @sam.id, -> { @check_in.reload.participant_ids }, 200)
      ]
    end

    def request_to(one, list)
      public_send(one.verb, "/api/#{one.path}", params: { **one.others, one.list => list }, as: :json, headers: @headers)
    end

    def call_tool(one, list)
      operation = Cairn::Operations.find(one.operation)
      action = operation.tool == operation.name ? {} : { action: operation.name }
      post "/mcp", headers: @headers.merge("Accept" => "application/json, text/event-stream"), as: :json,
        params: { jsonrpc: "2.0", id: 1, method: "tools/call",
          params: { name: operation.tool, arguments: { **action, **one.key, **one.others, one.list => list } } }
      response.parsed_body
    end

    # Everything the cases could change.
    def state
      [ @doors.reload.assignee_ids, @doors.blocker_ids, @walls.reload.priority, @nails.reload.assignee_ids, @nails.completed_at,
        @event.reload.attendee_ids, @check_in.reload.participant_ids, Todo.count, CalendarEvent.count, CheckIn.count ]
    end
end
