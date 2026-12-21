module Cairn
  module Operations
    # Boards, columns, labels and the hill chart.
    module Boards
      extend Operation::Catalog

      TOOL = "manage_board".freeze

      operation "create_board", "Starts a board with the columns To do, Doing and Done.",
        tool: TOOL, returns: :board, covers: %w[ boards#create ],
        params: { project_id: id!("The project's id"), name: text!("The board's name") },
        routes: [ [ "POST", "projects/:project_id/boards" ] ]

      operation "rename_board", "Renames a board or sets its finishing column (pass null or empty string to use the automatic rule).",
        tool: TOOL, returns: :board, covers: %w[ boards#update ], versioned: [ "board", :board_id ], idempotent: true,
        params: {
          board_id: id!("The board's id"),
          name: text("Its new name"),
          finishing_column_id: { type: %w[ integer string null ], description: "Column id that means finished on this board, or null for automatic" }
        }, routes: [ [ "PATCH", "boards/:board_id" ] ]

      operation "archive_board", "Archives a board: read-only until restored.",
        tool: TOOL, returns: :board, covers: %w[ boards/archives#create ],
        params: { board_id: id!("The board's id") }, routes: [ [ "POST", "boards/:board_id/archive" ] ]

      operation "restore_board", "Restores an archived board.",
        tool: TOOL, returns: :board, covers: %w[ boards/archives#destroy ],
        params: { board_id: id!("The board's id") }, routes: [ [ "DELETE", "boards/:board_id/archive" ] ]

      operation "add_column", "Adds a column at the end of a board.",
        tool: TOOL, covers: %w[ boards/columns#create ],
        params: { board_id: id!("The board's id"), name: text!("The column's name") }, routes: [ [ "POST", "boards/:board_id/columns" ] ]

      operation "update_column", "Renames a column, or puts it at a place on its board (0 is first).",
        tool: TOOL, covers: %w[ columns#update columns/positions#update ], idempotent: true,
        params: { column_id: id!("The column's id"), name: text("Its new name"), position: whole("Its place, 0 for first", minimum: 0) },
        routes: [ [ "PATCH", "columns/:column_id" ] ]

      operation "delete_column", "Deletes a column; one with cards needs another column on the board to take them.",
        scope: "manage", tool: TOOL, covers: %w[ columns#destroy ], destructive: true,
        params: { column_id: id!("The column's id"), cards_to_column_id: id("The column that takes its cards") },
        routes: [ [ "DELETE", "columns/:column_id" ] ]

      operation "create_label", "Makes a label for a project's cards.",
        tool: TOOL, covers: %w[ labels#create ],
        params: { project_id: id!("The project's id"), name: text!("The label's name"), color: choice(Label::COLORS, "Its color") },
        routes: [ [ "POST", "projects/:project_id/labels" ] ]

      operation "update_label", "Renames or recolors a label.",
        tool: TOOL, covers: %w[ labels#update ], idempotent: true,
        params: { label_id: id!("The label's id"), name: text("Its new name"), color: choice(Label::COLORS, "Its new color") },
        routes: [ [ "PATCH", "labels/:label_id" ] ]

      operation "delete_label", "Deletes a label and takes it off every card.",
        scope: "manage", tool: TOOL, covers: %w[ labels#destroy ], destructive: true,
        params: { label_id: id!("The label's id") }, routes: [ [ "DELETE", "labels/:label_id" ] ]

      operation "move_on_hill", "Puts a board or to-do list on the project's hill chart (0 to 49 is being figured out, 50 to 100 is getting done), or takes it off with hidden: true.",
        tool: TOOL, covers: %w[ hill_charts#create hill_charts#update hill_charts#destroy ], idempotent: true,
        params: { project_id: id!("The project's id"), type: choice(%w[ board todo_list ], "What to move", required: true),
          id: id!("Its id"), position: whole("0 to 100", minimum: 0, maximum: 100),
          hidden: flag("true to take it off the chart, false to put it back") },
        routes: [ [ "PATCH", "projects/:project_id/hill_chart" ] ]
    end
  end
end
