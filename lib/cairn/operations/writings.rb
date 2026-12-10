module Cairn
  module Operations
    # Messages and notes.
    module Writings
      extend Operation::Catalog

      TOOL = "write".freeze
      BODY = "in plain text; blank lines separate paragraphs".freeze

      operation "create_message", "Posts a message to a project's board, or with draft: true keeps it as a draft only you see.",
        tool: TOOL, returns: :writing, covers: %w[ messages#create ],
        params: { project_id: id!("The project's id"), title: text!("The title"), body: text("The message, #{BODY}"),
          category: choice(Message::CATEGORIES, "What kind of message it is"), draft: flag("Keep it as a draft") },
        routes: [ [ "POST", "projects/:project_id/messages" ] ]

      operation "update_message", "Edits a message, publishes your draft, or pins or unpins it.",
        tool: TOOL, returns: :writing, covers: %w[ messages#update messages/pins#create messages/pins#destroy ], versioned: [ "message", :message_id ], idempotent: true,
        params: { message_id: id!("The message's id"), title: text("New title"), body: text("New text, #{BODY}"),
          category: choice(Message::CATEGORIES, "New kind"), publish: flag("Publish a draft"), pinned: flag("true to pin it, false to unpin it") },
        routes: [ [ "PATCH", "messages/:message_id" ] ]

      operation "create_note", "Writes a note in a project's Docs & Files, or with draft: true keeps it as a draft only you see.",
        tool: TOOL, returns: :writing, covers: %w[ notes#create ],
        params: { project_id: id!("The project's id"), title: text!("The title"), body: text("The note, #{BODY}"),
          folder_id: id("The folder to put it in"), draft: flag("Keep it as a draft") },
        routes: [ [ "POST", "projects/:project_id/notes" ] ]

      operation "update_note", "Edits a note (its earlier version is kept), publishes your draft, or moves it.",
        tool: TOOL, returns: :writing, covers: %w[ notes#update notes/positions#update ], versioned: [ "note", :note_id ], idempotent: true,
        params: { note_id: id!("The note's id"), title: text("New title"), body: text("New text, #{BODY}"), publish: flag("Publish a draft"),
          folder_id: id_or_none("The folder to move it to; null for none"), position: whole("Its place among the notes, 0 for first", minimum: 0) },
        routes: [ [ "PATCH", "notes/:note_id" ] ]

      operation "restore_note", "Makes a note read as an earlier version of it again.",
        tool: TOOL, returns: :writing, covers: %w[ note_revisions#restore ],
        params: { note_id: id!("The note's id"), revision_id: id!("The version's id") }, routes: [ [ "POST", "notes/:note_id/restore" ] ]
    end
  end
end
