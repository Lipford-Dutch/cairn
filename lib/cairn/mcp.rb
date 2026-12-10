module Cairn
  # The MCP endpoint (POST /mcp): tools over Cairn::AgentApi, the same calls the
  # HTTP API makes. A server is built per request for the agent acting; a
  # read-only token gets only the tools that read.
  module Mcp
    TOOLS = [
      Tools::ListProjects, Tools::ReadProject, Tools::ReadItem, Tools::MyAssignments,
      Tools::Search, Tools::ListCheckIns,
      Tools::CreateCard, Tools::UpdateCard, Tools::MoveCard, Tools::AddStep, Tools::UpdateStep,
      Tools::CreateTodo, Tools::UpdateTodo, Tools::CompleteTodo, Tools::AddComment,
      Tools::AnswerCheckIn
    ].freeze

    INSTRUCTIONS = <<~TEXT.freeze
      Cairn is a project manager; you are a member of it, as yourself, on behalf of the person who added you.
      Everything you do is shown as done by you. Work like a careful teammate: read a card (read_item) before
      changing it, comment on progress as you go (add_comment), tick steps as you finish them (update_step),
      and move the card to its next column when the work is done (move_card). Ids come from list_projects,
      read_project and read_item; never guess one.
    TEXT

    def self.tools_for(agent_api)
      agent_api.read_only? ? TOOLS.reject(&:writes?) : TOOLS
    end

    def self.server(agent_api)
      MCP::Server.new(name: "cairn", title: "Cairn", version: Cairn::VERSION, instructions: INSTRUCTIONS,
        tools: tools_for(agent_api), server_context: { agent_api: agent_api })
    end
  end
end
