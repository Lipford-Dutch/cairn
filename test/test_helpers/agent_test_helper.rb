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
      "list_check_ins" => { project_id: projects(:alpha).id },
      "answer_check_in" => { check_in_id: check_ins(:weekly_alpha).id, body: "Changed" }
    }
  end

  def bearer(token)
    { "Authorization" => "Bearer #{token}" }
  end
end
