module Cairn
  module Operations
    # Docs & Files: folders, links and files.
    module Docs
      extend Operation::Catalog

      TOOL = "manage_docs".freeze

      operation "create_folder", "Makes a folder in a project's Docs & Files.",
        tool: TOOL, covers: %w[ folders#create ],
        params: { project_id: id!("The project's id"), name: text!("The folder's name"), parent_id: id("The folder it goes in") },
        routes: [ [ "POST", "projects/:project_id/folders" ] ]

      operation "update_folder", "Renames a folder or moves it into another.",
        tool: TOOL, covers: %w[ folders#update vault#move ], idempotent: true,
        params: { folder_id: id!("The folder's id"), name: text("Its new name"), parent_id: id_or_none("The folder to move it to; null for the top") },
        routes: [ [ "PATCH", "folders/:folder_id" ] ]

      operation "delete_folder", "Deletes an empty folder.",
        scope: "manage", tool: TOOL, covers: %w[ folders#destroy ], destructive: true,
        params: { folder_id: id!("The folder's id") }, routes: [ [ "DELETE", "folders/:folder_id" ] ]

      operation "add_link", "Adds a web link to a project's Docs & Files.",
        tool: TOOL, covers: %w[ project_links#create ],
        params: { project_id: id!("The project's id"), url: text!("The web address"), title: text("What to call it"), description: text("What it is"),
          folder_id: id("The folder to put it in") },
        routes: [ [ "POST", "projects/:project_id/links" ] ]

      operation "update_link", "Edits a link or moves it to a folder.",
        tool: TOOL, covers: %w[ project_links#update ], versioned: [ "project_link", :link_id ], idempotent: true,
        params: { link_id: id!("The link's id"), url: text("New address"), title: text("New title"), description: text("New description"),
          folder_id: id_or_none("The folder to move it to; null for the top") },
        routes: [ [ "PATCH", "links/:link_id" ] ]

      operation "update_file", "Retitles or describes a file, or moves it to a folder.",
        tool: TOOL, covers: %w[ project_files#update ], versioned: [ "project_file", :file_id ], idempotent: true,
        params: { file_id: id!("The file's id"), title: text("New title"), description: text("New description"),
          folder_id: id_or_none("The folder to move it to; null for the top") },
        routes: [ [ "PATCH", "files/:file_id" ] ]

      # Bytes do not go through MCP; the CLI and curl send them.
      operation "upload_files", "Uploads files to a project's Docs & Files, as multipart/form-data with files[] (or file).",
        tool: nil, covers: %w[ project_files#create ],
        params: { project_id: id!("The project's id"),
          files: { type: "array", items: { type: "string", format: "binary" }, description: "The files", required: true },
          folder_id: id("The folder to put them in") },
        routes: [ [ "POST", "projects/:project_id/files" ] ], aliases: { files: :file }
    end
  end
end
