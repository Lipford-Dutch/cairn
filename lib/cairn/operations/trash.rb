module Cairn
  module Operations
    # The trash: items stay in it for 30 days.
    module Trash
      extend Operation::Catalog

      TOOL = "manage_trash".freeze
      ITEM = { type: choice(AgentApi::Trash::KINDS, "What kind of item it is", required: true), id: id!("The item's id") }.freeze

      # A file or link deleted on the web is gone at once; here it goes to the trash first.
      operation "trash_item", "Moves a card, to-do, message, note, file or link to the project's trash, where it can be restored for 30 days.",
        tool: TOOL, covers: %w[ trash#create project_files#destroy project_links#destroy ], destructive: true, idempotent: true,
        params: ITEM, routes: [ [ "POST", "trash" ] ]

      operation "restore_item", "Takes an item out of the trash.",
        tool: TOOL, covers: %w[ trash#restore ], params: ITEM, routes: [ [ "POST", "trash/restore" ] ]

      operation "purge_item", "Deletes an item in the trash for good.",
        scope: "manage", tool: TOOL, covers: %w[ trash#destroy ], destructive: true,
        params: ITEM, routes: [ [ "DELETE", "trash" ] ]
    end
  end
end
