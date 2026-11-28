module Pmb
  module Mcp
    module Tools
      class CreateCard < Tool
        tool_name "create_card"
        description "Adds a card to a board, at the bottom of a column (the board's first column unless you name one). " \
          "Description is plain text; blank lines separate paragraphs."
        input_schema(
          properties: {
            board_id: { type: "integer", description: "The board's id, from read_project" },
            title: { type: "string", description: "A short title, up to 200 characters" },
            description: { type: "string", description: "What the card is about, in plain text" },
            column_id: { type: "integer", description: "The column to add it to; the first column if left out" },
            due_on: { type: "string", description: "A due date as YYYY-MM-DD" }
          },
          required: %w[ board_id title ]
        )
        writes

        def self.call(board_id:, title:, server_context:, **details)
          answer(server_context) { |api| api.create_card(board_id: board_id, title: title, **details.slice(:description, :column_id, :due_on)) }
        end
      end
    end
  end
end
