module Cairn
  module Mcp
    module Tools
      class ReadProject < Tool
        tool_name "read_project"
        description "Reads one project: its members, its boards with their columns and cards (ids, titles, places), " \
          "its to-do lists with their open to-dos, and its latest messages and notes. Use the ids it gives with read_item."
        input_schema(properties: { project_id: { type: "integer", description: "The project's id, from list_projects" } },
          required: %w[ project_id ])
        writes false

        def self.run(api, project_id:)
          api.read_project(project_id)
        end
      end
    end
  end
end
