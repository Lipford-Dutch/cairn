module Cairn
  module Operations
    # Cards and their steps.
    module Cards
      extend Operation::Catalog

      TOOL = "manage_cards".freeze
      REPEATS = { recurrence_rule: choice(Recurring::RULES, "How often it repeats once finished"),
        on_hold: flag("Whether it is waiting on something"), on_hold_reason: text("What it is waiting on") }.freeze

      operation "create_card", "Adds a card to a board, at the bottom of a column (the board's first column unless you name one). " \
          "Description is Markdown or plain text.",
        returns: :card, covers: %w[ columns/cards#create ],
        params: {
          board_id: id!("The board's id, from read_project"),
          title: text!("A short title, up to 200 characters"),
          description: text("What the card is about, in Markdown or plain text"),
          column_id: id("The column to add it to; the first column if left out"),
          due_on: date("A due date"),
          priority: choice(Card::Priority::NAMES, "Optional priority; leave it out unless the card needs to stand out"),
          milestone_id: id("Optional milestone id in this project")
        }, routes: [ [ "POST", "boards/:board_id/cards" ] ]

      operation "update_card", "Edits a card's title, description, due date, priority, assignees, what it is blocked by, column, or position. " \
          "Give only the fields you want to change; pass an empty string for due_on or priority to clear it.",
        returns: :card, covers: %w[ cards#update cards/placements#update cards/blockers#create cards/blockers#destroy ], versioned: [ "card", :card_id ], idempotent: true,
        params: {
          card_id: id!("The card's id, from read_project or read_item"),
          title: text("New title, up to 200 characters"),
          description: text("New description, in Markdown or plain text"),
          due_on: { type: "string", description: "Due date as YYYY-MM-DD, or empty string to clear" },
          priority: { type: %w[ string null ], enum: [ *Card::Priority::NAMES, "", nil ], description: "urgent, high, normal or low; null or empty string clears it" },
          milestone_id: { type: %w[ integer string null ], description: "Milestone id in this project, or null or empty string to clear" },
          assignee_ids: ids("Member ids assigned to this card"),
          blocked_by_ids: ids("Every card in this project this card waits on, replacing the list; an empty list clears it. " \
            "No card can block itself, and no loops"),
          column_id: id("Column id to move the card into"),
          position: whole("0-based position in the column"),
          **REPEATS
        }, routes: [ [ "PATCH", "cards/:card_id" ] ] do |api, card_id:, **changes|
        api.update_card(card_id, **changes)
      end

      operation "move_card", "Moves a card to a column of its board, at a place in it (0 is the top; leave it out for the bottom). " \
          "Read the card first (read_item) to get its board's column ids. Move it to the done column when the work is " \
          "finished, after commenting on what you did.",
        returns: :card, versioned: [ "card", :card_id ], idempotent: true,
        params: {
          card_id: id!("The card's id"),
          column_id: id!("The column to move it to, from read_item's columns"),
          position: whole("Its place in the column, 0 for the top", minimum: 0)
        } do |api, card_id:, column_id:, position: nil|
        api.move_card(card_id, column_id: column_id, position: position)
      end

      operation "add_step", "Adds a checklist step to a card, optionally with an assignee and due date. " \
          "Use steps to break a card's work into concrete, tickable milestones.",
        covers: %w[ cards/steps#create ],
        params: {
          card_id: id!("The card's id, from read_project or read_item"),
          title: text!("The step's title"),
          assignee_id: id("Optional member id assigned to the step"),
          due_on: date("Optional due date")
        }, routes: [ [ "POST", "cards/:card_id/steps" ] ] do |api, card_id:, **details|
        api.add_step(card_id, **details)
      end

      operation "update_step", "Ticks a step on a card as done (completed: true), unticks it (completed: false), or renames it, " \
          "gives it to someone or dates it. Tick each step as soon as you finish it, so people can follow your progress on the card.",
        covers: %w[ steps#update steps/completions#create steps/completions#destroy steps/positions#update ], idempotent: true,
        params: {
          step_id: id!("The step's id, from read_item on its card"),
          completed: flag("true to tick it, false to untick it"),
          title: text("A new title, if it should change"),
          assignee_id: id("The member to give it to"),
          due_on: { type: "string", description: "Due date as YYYY-MM-DD, or empty string to clear" },
          position: whole("Its place among the card's steps, 0 for first", minimum: 0)
        }, routes: [ [ "PATCH", "steps/:step_id" ] ] do |api, step_id:, **changes|
        api.update_step(step_id, **changes)
      end

      operation "delete_step", "Deletes a step from a card.",
        tool: TOOL, covers: %w[ steps#destroy ], destructive: true,
        params: { step_id: id!("The step's id") }, routes: [ [ "DELETE", "steps/:step_id" ] ]

      operation "archive_card", "Archives a card: off the board, kept.",
        tool: TOOL, returns: :card, covers: %w[ cards/archives#create ], idempotent: true,
        params: { card_id: id!("The card's id") }, routes: [ [ "POST", "cards/:card_id/archive" ] ]

      operation "restore_card", "Puts an archived card back on its board.",
        tool: TOOL, returns: :card, covers: %w[ cards/archives#destroy ], idempotent: true,
        params: { card_id: id!("The card's id") }, routes: [ [ "DELETE", "cards/:card_id/archive" ] ]

      operation "transfer_card", "Moves a card to a column on any board you may change, in this project or another, or copies it there.",
        tool: TOOL, returns: :card, covers: %w[ cards/transfers#create ],
        params: { card_id: id!("The card's id"), column_id: id!("The column it goes to"), mode: choice(Card::Transfer::MODES, "move (the default) or duplicate") },
        routes: [ [ "POST", "cards/:card_id/transfer" ] ]

      operation "label_card", "Puts one of the project's labels on a card.",
        tool: TOOL, returns: :card, covers: %w[ card_labels#create ], idempotent: true,
        params: { card_id: id!("The card's id"), label_id: id!("The label's id") }, routes: [ [ "POST", "cards/:card_id/labels" ] ]

      operation "unlabel_card", "Takes a label off a card.",
        tool: TOOL, returns: :card, covers: %w[ card_labels#destroy ], idempotent: true,
        params: { card_id: id!("The card's id"), label_id: id!("The label's id") }, routes: [ [ "DELETE", "cards/:card_id/labels/:label_id" ] ]

      operation "change_cards", "Moves, assigns or unassigns, dates or undates, prioritizes, labels, archives or trashes many cards " \
          "on a board at once: all of them, or none when one is refused.",
        tool: TOOL, covers: %w[ cards/bulk#create ],
        params: { board_id: id!("The board's id"), card_ids: ids("The cards' ids", required: true),
          change: choice(AgentApi::Cards::CHANGES, "What to do with them: undue clears the due date, trash moves them to trash", required: true),
          column_id: id("For move: the column"), assignee_id: id("For assign and unassign: the member"),
          due_on: date("For due: the date (required)"),
          priority: choice(Card::Priority::NAMES, "For priority: the level; leave it out to clear it"),
          label_id: id("For label: one of the project's labels"),
          milestone_id: { type: %w[ integer string null ], description: "For milestone: one of the project's milestones, or leave it out to clear" } },
        routes: [ [ "POST", "boards/:board_id/cards/bulk" ] ]

      operation "link_github", "Links a card to a GitHub pull request or issue, so it shows its state and a merge can finish the card.",
        tool: TOOL, covers: %w[ github_links#create ],
        params: { card_id: id!("The card's id"), url: text!("The pull request's or issue's address") }, routes: [ [ "POST", "cards/:card_id/github_links" ] ]

      operation "unlink_github", "Removes a card's link to a pull request or issue.",
        tool: TOOL, covers: %w[ github_links#destroy ], destructive: true,
        params: { github_link_id: id!("The link's id, from link_github") }, routes: [ [ "DELETE", "github_links/:github_link_id" ] ]
    end
  end
end
