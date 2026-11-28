module Pmb
  module Mcp
    module Tools
      class Search < Tool
        tool_name "search"
        description "Searches every project you are on for cards, steps, to-dos, messages, notes and comments. " \
          "Each word matches as a prefix and every word must match; matched words come back in **bold**. " \
          "Use it to find an item by what it says, then read_item on the result's item to read it in full."
        input_schema(
          properties: {
            query: { type: "string", description: "The words to look for" },
            project_id: { type: "integer", description: "Only this project, from list_projects" },
            kind: { type: "string", enum: ::Search::KINDS, description: "Only this kind of item" }
          },
          required: %w[ query ]
        )
        writes false

        def self.call(query:, server_context:, project_id: nil, kind: nil)
          answer(server_context) { |api| api.search(query, project_id: project_id, kind: kind) }
        end
      end
    end
  end
end
