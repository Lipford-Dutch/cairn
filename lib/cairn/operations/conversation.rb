module Cairn
  module Operations
    # Comments and reactions.
    module Conversation
      extend Operation::Catalog

      TOOL = "manage_comments".freeze

      operation "add_comment", "Comments on a card, to-do, message, note, file, link, calendar event or check-in answer, as you. Use it to report " \
          "progress while you work and to say what you did when you finish: what changed, where, and anything left open. Plain text; " \
          "blank lines separate paragraphs.",
        covers: %w[ comments#create ],
        params: {
          type: choice(AgentApi::ITEM_TYPES, "What kind of item it is", required: true),
          id: id!("The item's id"),
          body: text!("The comment, in plain text")
        },
        routes: { "cards" => "card", "todos" => "todo", "messages" => "message", "notes" => "note", "files" => "project_file", "links" => "project_link",
          "calendar_events" => "calendar_event", "check_in_answers" => "check_in_answer" }
          .map { |path, type| [ "POST", "#{path}/:id/comments", { type: type } ] } do |api, type:, id:, body:|
        api.add_comment(type, id, body: body)
      end

      operation "update_comment", "Edits a comment you wrote.",
        tool: TOOL, covers: %w[ comments#update ], versioned: [ "comment", :comment_id ], idempotent: true,
        params: { comment_id: id!("The comment's id"), body: text!("The new comment, in plain text") }, routes: [ [ "PATCH", "comments/:comment_id" ] ]

      operation "delete_comment", "Deletes a comment you wrote.",
        tool: TOOL, covers: %w[ comments#destroy ], destructive: true,
        params: { comment_id: id!("The comment's id") }, routes: [ [ "DELETE", "comments/:comment_id" ] ]

      operation "react", "Reacts to an item or comment with an emoji, or takes your reaction away.",
        tool: TOOL, covers: %w[ reactions#create reactions#destroy ], idempotent: true,
        params: { type: choice(AgentApi::Conversation::REACTABLE, "What kind of thing it is", required: true), id: id!("Its id"),
          emoji: choice(Reaction::EMOJIS, "The emoji", required: true), remove: flag("true to take your reaction away") },
        routes: [ [ "POST", "reactions" ], [ "DELETE", "reactions", { remove: true } ] ]
    end
  end
end
