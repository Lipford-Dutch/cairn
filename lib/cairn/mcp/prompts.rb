module Cairn
  module Mcp
    # Things a person can ask their agent for by name. Each is words to
    # start from, naming the tools that do it; the ids are checked by those.
    module Prompts
      def self.prompt(name, description, *arguments, &write)
        list = arguments.map { |key, about| MCP::Prompt::Argument.new(name: key.to_s, description: about, required: true) }
        MCP::Prompt.define(name: name, description: description, arguments: list) do |args, server_context: nil|
          text = write.call(**args.to_h.symbolize_keys.slice(*arguments.map(&:first)).transform_values { |value| value.to_s[/\A\d{1,18}\z/] || "(not an id)" })
          MCP::Prompt::Result.new(description: description,
            messages: [ MCP::Prompt::Message.new(role: "user", content: MCP::Content::Text.new(text)) ])
        end
      end

      ALL = [
        prompt("project_catchup", "Say what happened lately in a project and what needs attention.", [ :project_id, "The project's id" ]) do |project_id:|
          "Catch me up on Cairn project #{project_id}. Read it with read_project, and what happened lately with list_events " \
            "(project_id #{project_id}). Then tell me briefly what was finished, what moved, what is overdue or waiting on someone, " \
            "and what I should look at first. Change nothing."
        end,
        prompt("triage_board", "Go through a board's cards and suggest what to do with each.", [ :board_id, "The board's id" ]) do |board_id:|
          "Triage Cairn board #{board_id}. Read it with read_item (type board), then the cards that need it. Find cards with no " \
            "assignee or date, ones past due, ones that look finished and ones that repeat another. Suggest a change for each in a " \
            "short list, and wait for me to agree before you make any."
        end,
        prompt("draft_checkin", "Draft an answer to a check-in from what was done.", [ :check_in_id, "The check-in's id" ]) do |check_in_id:|
          "Draft my answer to Cairn check-in #{check_in_id}. Read it with read_item (type check_in), then what was done since it last " \
            "asked with list_events and my_assignments. Write a few plain sentences, show them to me, and post them with " \
            "answer_check_in only when I agree."
        end
      ].freeze
    end
  end
end
