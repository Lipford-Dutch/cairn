# Agents for tests: Pat's agent on a project with a fresh token, and the
# headers an agent sends.
module AgentTestHelper
  def agent_token_on(project, agent: members(:pats_agent), read_only: false)
    project.memberships.find_or_create_by!(member: agent)
    AgentToken.issue!(agent, read_only: read_only)
  end

  # Arguments that work for each MCP tool on Alpha's fixtures.
  def tool_arguments
    {
      "create_card" => { board_id: boards(:alpha_board).id, title: "Changed" },
      "update_card" => { card_id: cards(:frame_walls).id, title: "Changed" },
      "move_card" => { card_id: cards(:frame_walls).id, column_id: columns(:alpha_done).id },
      "add_step" => { card_id: cards(:frame_walls).id, title: "Added step" },
      "update_step" => { step_id: steps(:layout).id, completed: false },
      "create_todo" => { todo_list_id: todo_lists(:punch).id, title: "Added todo" },
      "update_todo" => { todo_id: todos(:nails).id, title: "Changed" },
      "complete_todo" => { todo_id: todos(:nails).id },
      "add_comment" => { type: "card", id: cards(:frame_walls).id, body: "Changed" },
      "list_projects" => {}, "my_assignments" => {},
      "read_project" => { project_id: projects(:alpha).id },
      "read_item" => { type: "card", id: cards(:frame_walls).id },
      "search" => { query: "frame" },
      "list_items" => { type: "cards", project_id: projects(:alpha).id },
      "list_events" => {},
      "manage_project" => { action: "update_project", project_id: projects(:alpha).id, name: "Changed" },
      "manage_board" => { action: "rename_board", board_id: boards(:alpha_board).id, name: "Changed" },
      "manage_cards" => { action: "archive_card", card_id: cards(:frame_walls).id },
      "manage_todos" => { action: "create_todo_list", project_id: projects(:alpha).id, name: "Added list" },
      "write" => { action: "create_note", project_id: projects(:alpha).id, title: "Added note" },
      "manage_docs" => { action: "create_folder", project_id: projects(:alpha).id, name: "Added folder" },
      "manage_calendar" => { action: "create_calendar_event", project_id: projects(:alpha).id, title: "Pour", starts_at: "2026-12-25T09:00", ends_at: "2026-12-25T10:00" },
      "manage_check_ins" => { action: "create_check_in", project_id: projects(:alpha).id, question: "How did it go?" },
      "manage_comments" => { action: "react", type: "card", id: cards(:frame_walls).id, emoji: "👍" },
      "manage_trash" => { action: "trash_item", type: "card", id: cards(:frame_walls).id },
      "next_work" => {},
      "report_work" => { work_request_id: 1, claim: "none", status: "started" },
      "me" => {},
      "read_work" => { work_request_id: queued_work.id },
      "start_work" => { type: "card", id: cards(:frame_walls).id, agent_id: members(:pats_agent).id },
      "cancel_work" => { work_request_id: queued_work.id },
      "list_check_ins" => { project_id: projects(:alpha).id },
      "answer_check_in" => { check_in_id: check_ins(:weekly_alpha).id, body: "Changed" }
    }
  end

  # Work queued for Pat's agent on a card in Alpha, made as assigning it would.
  def queued_work(agent: members(:pats_agent), item: cards(:hang_doors), by: members(:person))
    WorkRequest.where(agent: agent, item: item).unfinished.first ||
      WorkRequest.create!(agent: agent, requested_by: by, project: item.project, item: item, title: item.title, path: item.work_path)
  end

  # A personal access token for a person, with these scopes besides read.
  def personal_token(person, *scopes, name: "Test token")
    # Stored directly: a client account keeps one made before it was one.
    secret = AccessToken::PERSONAL_PREFIX + SecureRandom.base58(43)
    AccessToken.create!(member: person, name: name, scopes: AccessToken.normalize_scopes(scopes), digest: AccessToken.digest_of(secret))
    secret
  end

  # One of everything the API names by id in a path, by the path's word for
  # it, in a project and made by someone on it.
  def api_records(project, by:)
    board = Board.start(project: project, by: by, name: "Walk")
    card = board.columns.first.add_card(by: by, title: "Walk card")
    list = TodoList.start(project: project, by: by, name: "Walk list")
    check_in = CheckIn.start(project: project, by: by, question: "Walk?")
    file = ProjectFile.upload(project: project, by: by,
      files: [ Rack::Test::UploadedFile.new(StringIO.new("walk"), "text/plain", original_filename: "walk.txt") ]).first
    { "projects" => project, "boards" => board, "columns" => board.columns.first, "cards" => card,
      "steps" => card.add_step(by: by, title: "Walk step"), "labels" => Label.create_for(project: project, by: by, name: "Walk"),
      "milestones" => Milestone.start(project: project, by: by, name: "Walk milestone"),
      "todo_lists" => list, "todo_groups" => TodoGroup.start(todo_list: list, by: by, name: "Walk group"),
      "todos" => list.add_todo(by: by, title: "Walk to-do"),
      "messages" => Message.write(project: project, by: by, title: "Walk message", body: "<p>x</p>"),
      "notes" => Note.write(project: project, by: by, title: "Walk note", body: "<p>x</p>"),
      "folders" => Folder.make(project: project, by: by, name: "Walk folder"), "files" => file,
      "links" => ProjectLink.add(project: project, by: by, url: "https://example.com"),
      "calendar_events" => CalendarEvent.schedule(project: project, by: by, title: "Walk", starts_at: 1.day.from_now, ends_at: 2.days.from_now),
      "check_ins" => check_in, "check_in_answers" => check_in.answer(by: by, body: "<p>x</p>"),
      "comments" => card.comment(by: by, body: "<p>x</p>"), "members" => by,
      "github_links" => GithubLink.add(card: card, url: "https://github.com/o/r/pull/1", by: by),
      "work" => WorkRequest.create!(agent: Member.create!(kind: "agent", name: "Walker", owned_by: by), requested_by: by, project: project, item: card, title: "x", path: "/x") }
  end

  # Every route of the HTTP API but the connector's, as verb, path and the
  # operation it runs (nil for one that runs none).
  def api_routes
    Rails.application.routes.routes.filter_map do |route|
      path = route.path.spec.to_s.delete_suffix("(.:format)")
      next if !path.start_with?("/api/") || path.start_with?("/api/connector/") || path.include?("*")
      # Link v1's routes take a connection's token, never an agent's (test/integration/link_v1_test.rb).
      next if route.defaults[:controller].to_s.start_with?("api/link_v1/")

      operation = route.defaults[:cairn_operation]
      [ route.verb, path, operation && Cairn::Operations.find(operation) ]
    end
  end

  # Something of the right shape for everything an operation needs.
  def filler_for(operation)
    (operation&.required || []).to_h do |name|
      schema = operation.params[name]
      value = case schema[:type]
      when "integer" then 1
      when "array" then [ 1 ]
      else schema[:enum]&.first || "x"
      end
      [ name, value ]
    end
  end

  def bearer(token)
    { "Authorization" => "Bearer #{token}" }
  end
end
