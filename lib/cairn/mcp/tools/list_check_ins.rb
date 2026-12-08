module Cairn
  module Mcp
    module Tools
      class ListCheckIns < Tool
        tool_name "list_check_ins"
        description "Lists a project's automatic check-ins with their schedule, participants, current round date, " \
          "whether you have answered the current round, and the latest answers."
        input_schema(
          properties: {
            project_id: { type: "integer", description: "The project's id" }
          },
          required: %w[ project_id ]
        )
        writes false

        def self.run(api, project_id:)
          api.list_check_ins(project_id)
        end
      end
    end
  end
end
