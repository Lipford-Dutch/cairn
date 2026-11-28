module Pmb
  module Mcp
    module Tools
      class ListProjects < Tool
        tool_name "list_projects"
        description "Lists the pmb projects you are a member of, with their ids. Start here; then use read_project " \
          "to see a project's boards, cards, to-do lists, messages and notes."
        input_schema(properties: {})
        writes false

        def self.call(server_context:)
          answer(server_context, &:list_projects)
        end
      end
    end
  end
end
