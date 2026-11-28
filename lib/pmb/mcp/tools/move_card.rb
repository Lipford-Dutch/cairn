module Pmb
  module Mcp
    module Tools
      class MoveCard < Tool
        tool_name "move_card"
        description "Moves a card to a column of its board, at a place in it (0 is the top; leave it out for the bottom). " \
          "Read the card first (read_item) to get its board's column ids. Move it to the done column when the work is " \
          "finished, after commenting on what you did."
        input_schema(
          properties: {
            card_id: { type: "integer", description: "The card's id" },
            column_id: { type: "integer", description: "The column to move it to, from read_item's columns" },
            position: { type: "integer", minimum: 0, description: "Its place in the column, 0 for the top" }
          },
          required: %w[ card_id column_id ]
        )
        writes

        def self.call(card_id:, column_id:, server_context:, position: nil)
          answer(server_context) { |api| api.move_card(card_id, column_id: column_id, position: position) }
        end
      end
    end
  end
end
