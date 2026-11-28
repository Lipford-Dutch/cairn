module Pmb
  module Mcp
    module Tools
      class MyAssignments < Tool
        tool_name "my_assignments"
        description "Lists the open cards, to-dos and card steps assigned to you, across every project you are on. " \
          "Check it to see what is yours to do."
        input_schema(properties: {})
        writes false

        def self.call(server_context:)
          answer(server_context, &:assignments)
        end
      end
    end
  end
end
