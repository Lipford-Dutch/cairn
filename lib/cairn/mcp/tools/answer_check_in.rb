module Cairn
  module Mcp
    module Tools
      class AnswerCheckIn < Tool
        tool_name "answer_check_in"
        description "Posts or updates your answer to a project's automatic check-in for the current round " \
          "(or an explicit YYYY-MM-DD asked_on date). Plain text; blank lines separate paragraphs."
        input_schema(
          properties: {
            check_in_id: { type: "integer", description: "The check-in's id" },
            body: { type: "string", description: "Your answer, in plain text" },
            asked_on: { type: "string", description: "Optional YYYY-MM-DD date for the round (defaults to the current round)" }
          },
          required: %w[ check_in_id body ]
        )
        writes

        def self.run(api, check_in_id:, body:, asked_on: nil)
          api.answer_check_in(check_in_id, body: body, asked_on: asked_on)
        end
      end
    end
  end
end
